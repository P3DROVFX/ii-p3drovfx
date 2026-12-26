#!/usr/bin/env node
"use strict";

const assert = require("assert");
const fs = require("fs");
const path = require("path");
const vm = require("vm");

function loadQmlJs(filename) {
    const full = path.join(__dirname, "..", "logic", filename);
    const src = fs.readFileSync(full, "utf8").replace(/^\s*\.pragma\s+library\s*/m, "");
    const imports = [];
    const body = src.replace(/^\s*\.import\s+"([^"]+)"\s+as\s+(\w+)\s*$/gm, (_, file, name) => {
        imports.push([name, loadQmlJs(file)]);
        return "";
    });
    const sandbox = { console, Math, Date, Number, String, Boolean, Array, Object, RegExp, parseInt, parseFloat, isFinite, decodeURIComponent, encodeURIComponent };
    vm.createContext(sandbox);
    for (const [name, lib] of imports)
        sandbox[name] = lib;
    vm.runInContext(body, sandbox, { filename });
    return sandbox;
}

const Utils = loadQmlJs("VideoUtils.js");
const Settings = loadQmlJs("VideoSettings.js");
const History = loadQmlJs("VideoHistory.js");
const Playlist = loadQmlJs("VideoPlaylist.js");
const Shuffle = loadQmlJs("VideoShuffle.js");
const Folders = loadQmlJs("VideoFolders.js");
const AudioOutputs = loadQmlJs("AudioOutputs.js");

function eq(a, b) {
    assert.deepStrictEqual(JSON.parse(JSON.stringify(a)), JSON.parse(JSON.stringify(b)));
}

let passed = 0;
function test(name, fn) {
    fn();
    passed++;
    console.log("PASS " + name);
}

test("titles read release names with spaces and keep versions and dashes", () => {
    const t = Utils.titleFromPath;
    eq(t("/v/The.Ramparts.of.Ice.S02E12.WEB-DL.AAC2.0.H.264.MSubs-ToonsHub.mkv"), "The Ramparts of Ice S02E12 WEB-DL AAC2.0 H 264 MSubs-ToonsHub");
    eq(t("/v/S05E01 - Live Free or Die.mp4"), "S05E01 - Live Free or Die");
    eq(t("/v/my_holiday-2024.mp4"), "my holiday-2024");
    eq(t("/v/my-holiday-clip.mp4"), "my holiday clip");
    eq(t("/v/...mp4").length > 0, true);
});

test("AudioOutputs: one entry per plugged output, one sound API", () => {
    const names = ["pipewire", "pipewire/hdmi1", "pipewire/speaker", "pipewire/ii_multi_output", "pipewire/bluez_output.X",
        "pulse/hdmi1", "pulse/speaker", "alsa", "alsa/hdmi:CARD=NVidia,DEV=0", "jack", "openal", "sdl"];
    const devices = [{ name: "auto", description: "Autoselect" }].concat(names.map(n => ({ name: n, description: "D " + n })));
    const sinks = [
        { name: "hdmi1", label: "HDMI 1", description: "Card HDMI", icon: "tv", plugged: false, isDefault: false },
        { name: "speaker", label: "Speaker", description: "Card Speaker", icon: "speaker", plugged: true, isDefault: false },
        { name: "bluez_output.X", label: "Buds", description: "Buds", icon: "headphones", plugged: true, isDefault: true }
    ];
    const labels = (s, active) => AudioOutputs.list(devices, s, active).map(d => d.label);
    eq(labels(sinks, "auto"), ["Speaker", "Buds"]);
    eq(labels(sinks, "pipewire/hdmi1"), ["HDMI 1", "Speaker", "Buds"]);
    eq(labels(sinks, "alsa/hdmi:CARD=NVidia,DEV=0"), ["Speaker", "Buds", "D alsa/hdmi:CARD=NVidia,DEV=0"]);
    eq(AudioOutputs.list(devices, sinks, "auto").map(d => d.detail), ["Card Speaker", ""]);
    // Without a sound server to ask, still a single API.
    eq(labels([], "auto"), ["D pipewire/hdmi1", "D pipewire/speaker", "D pipewire/bluez_output.X"]);
    // QtMultimedia uses the bare sink names.
    eq(AudioOutputs.list([{ name: "hdmi1" }, { name: "speaker" }], sinks, "auto").map(d => d.name), ["speaker"]);
    eq(AudioOutputs.labelFor(sinks, "pulse/bluez_output.X"), "Buds");
    eq(AudioOutputs.defaultLabel(sinks), "Buds");
});

test("VideoSettings: high quality unless the user asks to save power", () => {
    eq(Settings.getOpt({}, "quality"), "high");
    eq(Settings.normalizeValue("quality", "balanced"), "high");
    eq(Settings.normalizeValue("quality", "fast"), "fast");
});

test("natural sort orders ep 2 before ep 10", () => {
    const arr = ["ep 10.mp4", "ep 2.mp4", "ep 1.mp4", "ep 20.mp4", "ep 3.mp4"];
    arr.sort((a, b) => Utils.naturalCompare(a, b));
    eq(arr, ["ep 1.mp4", "ep 2.mp4", "ep 3.mp4", "ep 10.mp4", "ep 20.mp4"]);
});

test("natural sort and normText handle accents", () => {
    const arr = ["Épisode 10", "episode 2", "Áudio 1", "audio 2", "Coração", "coracao"];
    arr.sort((a, b) => Utils.naturalCompare(a, b));
    assert.strictEqual(arr[0], "Áudio 1");
    assert.strictEqual(arr[1], "audio 2");
    assert.strictEqual(Utils.normText("Vídeo São Paulo"), "video sao paulo");
    assert.ok(Utils.naturalCompare("episode 2", "Épisode 10") < 0);
});

test("url detection and stripping credentials/query/fragment", () => {
    assert.strictEqual(Utils.isUrl("/home/u/v.mp4"), false);
    assert.strictEqual(Utils.isUrl("file:///home/u/v.mp4"), false);
    assert.strictEqual(Utils.isUrl("https://example.com/v.mp4"), true);
    assert.strictEqual(Utils.isUrl("rtsp://cam.local/live"), true);

    assert.strictEqual(
        Utils.publicUrl("https://user:secret@cdn.example.com/video/movie.mp4?token=abc&expires=99#t=10"),
        "https://cdn.example.com/video/movie.mp4"
    );
    assert.strictEqual(Utils.hasCredentialsOrTokens("https://user:pass@example.com/a.mp4"), true);
    assert.strictEqual(Utils.hasCredentialsOrTokens("https://example.com/a.mp4?token=xyz"), true);
    assert.strictEqual(Utils.hasCredentialsOrTokens("https://example.com/a.mp4?X-Amz-Signature=123"), true);
    assert.strictEqual(Utils.hasCredentialsOrTokens("https://example.com/a.mp4?lang=en"), false);
    assert.strictEqual(Utils.publicUrl("/tmp/my movie.mp4"), "/tmp/my movie.mp4");
});

test("file url encode/decode round trip", () => {
    const p = "/home/user/Vídeos/ep 01 (final).mp4";
    assert.strictEqual(Utils.decodeFileUrl(Utils.encodeFileUrl(p)), p);
    assert.strictEqual(Utils.normalizePath("file:///home/user/my%20clip.mp4"), "/home/user/my clip.mp4");
});

test("m3u round trip with relative paths, #EXTINF, BOM, CRLF, file://", () => {
    const items = [
        { path: "/videos/season1/ep 1.mp4", title: "Pilot", dur: 1423 },
        { path: "/videos/season1/sub/ep 2.mkv", title: "Second Episode", dur: 1500 },
        { path: "https://example.com/stream.m3u8", title: "Live Stream", dur: 0 }
    ];
    const serialized = Playlist.serializeM3u(items, "/videos/season1");
    assert.ok(serialized.startsWith("#EXTM3U\n"));
    assert.ok(serialized.includes("#EXTINF:1423,Pilot\nep 1.mp4\n"));
    assert.ok(serialized.includes("#EXTINF:1500,Second Episode\nsub/ep 2.mkv\n"));
    assert.ok(serialized.includes("#EXTINF:-1,Live Stream\nhttps://example.com/stream.m3u8\n"));

    const crlfBom = "\uFEFF" + serialized.replace(/\n/g, "\r\n");
    const parsed = Playlist.parseM3u(crlfBom, "/videos/season1");
    assert.strictEqual(parsed.length, 3);
    eq(parsed[0], { path: "/videos/season1/ep 1.mp4", title: "Pilot", dur: 1423 });
    eq(parsed[1], { path: "/videos/season1/sub/ep 2.mkv", title: "Second Episode", dur: 1500 });
    eq(parsed[2], { path: "https://example.com/stream.m3u8", title: "Live Stream", dur: 0 });

    const withFileUri = "\uFEFF#EXTM3U\r\n#EXTINF:65,Meu Clipe\r\nfile:///home/u/V%C3%ADdeos/meu%20clipe.mp4\r\n";
    const parsedUri = Playlist.parseM3u(withFileUri, "/other");
    eq(parsedUri[0], { path: "/home/u/Vídeos/meu clipe.mp4", title: "Meu Clipe", dur: 65 });
});

test("settings defaults, sparse diff, validation, clamping", () => {
    assert.strictEqual(Settings.getOpt({}, "volume"), 100);
    assert.strictEqual(Settings.getOpt({}, "resume"), "always");
    assert.strictEqual(Settings.getOpt({ resume: "bogus" }, "resume"), "always");
    assert.strictEqual(Settings.getOpt({ volume: 999 }, "volume"), 150);
    assert.strictEqual(Settings.getOpt({ volume: -5 }, "volume"), 0);

    let overrides = {};
    overrides = Settings.setOpt(overrides, "volume", 100); // default -> not stored
    eq(overrides, {});
    overrides = Settings.setOpt(overrides, "volume", 72);
    overrides = Settings.setOpt(overrides, "privateMode", true);
    overrides = Settings.setOpt(overrides, "unknownKey", 42);
    eq(overrides, { volume: 72, privateMode: true });
    overrides = Settings.setOpt(overrides, "volume", 100);
    eq(overrides, { privateMode: true });
});

test("resume and history rules", () => {
    // Shorter than 120s: ignore position, not done
    eq(History.computeProgress(45, 90), { pos: 0, dur: 90, done: false });
    // Under 10s watched: position cleared
    eq(History.computeProgress(8, 600), { pos: 0, dur: 600, done: false });
    // Normal mid-watch
    eq(History.computeProgress(120, 600), { pos: 120, dur: 600, done: false });
    // >= 95%
    eq(History.computeProgress(575, 600), { pos: 0, dur: 600, done: true });
    // Last 90s on a long video (e.g. 3600s, at 3520s -> 80s left)
    eq(History.computeProgress(3520, 3600), { pos: 0, dur: 3600, done: true });

    const s = History.emptyStore();
    History.recordProgress(s, "/a.mp4", 200, 1000, "A", 10);
    History.recordProgress(s, "/b.mp4", 40, 60, "B", 20);
    History.recordProgress(s, "/c.mp4", 960, 1000, "C", 30);
    assert.strictEqual(History.resumePosition(s, "/a.mp4"), 200);
    assert.strictEqual(History.resumePosition(s, "/b.mp4"), 0);
    assert.strictEqual(History.resumePosition(s, "/c.mp4"), 0);
    assert.strictEqual(s.items[0].path, "/c.mp4");
    assert.strictEqual(History.continueWatching(s, 10).length, 1);
    assert.strictEqual(History.continueWatching(s, 10)[0].path, "/a.mp4");

    assert.strictEqual(History.toggleFavorite(s, "/a.mp4"), true);
    assert.strictEqual(History.isFavorite(s, "/a.mp4"), true);
    assert.strictEqual(History.toggleFavorite(s, "/a.mp4"), false);
    assert.strictEqual(History.isFavorite(s, "/a.mp4"), false);

    assert.strictEqual(History.forget(s, "/a.mp4"), true);
    assert.strictEqual(History.resumePosition(s, "/a.mp4"), 0);

    // Cap at 500 items
    for (let i = 0; i < 520; i++) {
        History.recordProgress(s, "/v" + i + ".mp4", 50, 500, "V" + i, 100 + i);
    }
    assert.strictEqual(s.items.length, 500);
    assert.strictEqual(s.items[0].path, "/v519.mp4");
});

test("shuffle order is stable, anchored, loops, and supports prev history", () => {
    const o1 = Shuffle.buildOrder(10, 3, 42);
    const o2 = Shuffle.buildOrder(10, 3, 42);
    eq(o1, o2);
    assert.strictEqual(o1[0], 3);
    assert.strictEqual(new Set(o1).size, 10);

    const last = o1[o1.length - 1];
    assert.strictEqual(Shuffle.nextIndex({ order: o1, seed: 42 }, 10, last, false).index, -1);
    assert.strictEqual(Shuffle.nextIndex({ order: o1, seed: 42 }, 10, last, true).index, 3);
    assert.strictEqual(Shuffle.prevIndex([3, 7, 1]), 1);
    assert.strictEqual(Shuffle.prevIndex([]), -1);
});

test("toArray handles array-like sequences and serializeM3u accepts them", () => {
    const fakeQmlList = { 0: "file:///a.mp4", 1: "file:///b.mp4", length: 2 };
    eq(Utils.toArray(fakeQmlList), ["file:///a.mp4", "file:///b.mp4"]);
    eq(Utils.toArray(null), []);
    eq(Utils.toArray("/only.mp4"), ["/only.mp4"]);
    const fakeItems = {
        0: { path: "/v/1.mp4", title: "One", dur: 10 },
        length: 1
    };
    const m3u = Playlist.serializeM3u(fakeItems, "/v");
    assert.ok(m3u.includes("#EXTINF:10,One\n1.mp4\n"));
});

test("isSafeOpenRequestPath enforces runtime/cache dir and prefix", () => {
    assert.strictEqual(Utils.isSafeOpenRequestPath("/run/user/1000/ii-video-open.abc", "/run/user/1000", "/home/u/.cache"), true);
    assert.strictEqual(Utils.isSafeOpenRequestPath("/home/u/.cache/ii-video-open.xyz", "/run/user/1000", "/home/u/.cache"), true);
    assert.strictEqual(Utils.isSafeOpenRequestPath("/tmp/ii-video-open.abc", "/run/user/1000", "/home/u/.cache"), false);
    assert.strictEqual(Utils.isSafeOpenRequestPath("/run/user/1000/other.txt", "/run/user/1000", "/home/u/.cache"), false);
    assert.strictEqual(Utils.isSafeOpenRequestPath("/run/user/1000/ii-video-open../x", "/run/user/1000", "/home/u/.cache"), false);
});

test("isWatched, setWatched, progress, and non-enumerable O(1) index", () => {
    const s = History.emptyStore();
    assert.strictEqual(History.isWatched(s, "/x.mp4"), false);
    assert.strictEqual(History.progress(s, "/x.mp4"), 0);

    History.recordProgress(s, "/w.mp4", 250, 1000, "W", 10);
    assert.strictEqual(History.isWatched(s, "/w.mp4"), false);
    assert.strictEqual(History.progress(s, "/w.mp4"), 0.25);

    History.setWatched(s, "/w.mp4", true, "W", 20);
    assert.strictEqual(History.isWatched(s, "/w.mp4"), true);
    assert.strictEqual(History.progress(s, "/w.mp4"), 1);
    assert.strictEqual(History.resumePosition(s, "/w.mp4"), 0);

    History.setWatched(s, "/w.mp4", false, "W", 30);
    assert.strictEqual(History.isWatched(s, "/w.mp4"), false);
    assert.strictEqual(History.progress(s, "/w.mp4"), 0);

    History.setWatched(s, "/new.mp4", true, "New", 40);
    assert.strictEqual(History.isWatched(s, "/new.mp4"), true);

    History.toggleFavorite(s, "/fav.mp4");
    assert.strictEqual(History.isFavorite(s, "/fav.mp4"), true);
    const dumped = JSON.parse(JSON.stringify(s));
    assert.strictEqual("_index" in dumped, false);
    assert.strictEqual("_favSet" in dumped, false);

    History.clearStore(s);
    assert.strictEqual(History.isWatched(s, "/new.mp4"), false);
    assert.strictEqual(History.isFavorite(s, "/fav.mp4"), true);
});

test("folder browsing handles nesting, folder-only parents, special chars, nested roots, trailing slash, and 5000 items under 20 ms", () => {
    const items = [
        { path: "/Videos/root.mp4", title: "Root", folder: "/Videos", mtime: 10, dur: 100, thumb: "/t/r.jpg" },
        { path: "/Videos/Trips/a.mp4", title: "Alpha", folder: "/Videos/Trips", mtime: 20, dur: 200, thumb: "/t/a.jpg" },
        { path: "/Videos/Trips/2025/b.mp4", title: "Beta", folder: "/Videos/Trips/2025", mtime: 30, dur: 300, thumb: "/t/b.jpg" },
        { path: "/Videos/OnlySubs/Deep/Layer/c.mp4", title: "Deep", folder: "/Videos/OnlySubs/Deep/Layer", mtime: 40, dur: 400, thumb: "" },
        { path: "/Videos/Ação 100% #1/ep 2.mp4", title: "Ep 2", folder: "/Videos/Ação 100% #1/", mtime: 50, dur: 500, thumb: "/t/e2.jpg" },
        { path: "/Videos/Ação 100% #1/ep 10.mp4", title: "Ep 10", folder: "/Videos/Ação 100% #1", mtime: 60, dur: 600, thumb: "/t/e10.jpg" }
    ];

    const vRoot = Folders.browseFolder(items, "/Videos/", { sort: "name" });
    eq(vRoot.videos.map(x => x.title), ["Root"]);
    eq(vRoot.subfolders.map(s => [s.name, s.count]), [
        ["Ação 100% #1", 2],
        ["OnlySubs", 1],
        ["Trips", 2]
    ]);

    const vTrips = Folders.browseFolder(items, "/Videos/Trips", { sort: "name" });
    eq(vTrips.videos.map(x => x.title), ["Alpha"]);
    eq(vTrips.subfolders.map(s => [s.name, s.count]), [["2025", 1]]);

    const vOnly = Folders.browseFolder(items, "/Videos/OnlySubs", {});
    eq(vOnly.videos.length, 0);
    eq(vOnly.subfolders.map(s => [s.name, s.count]), [["Deep", 1]]);

    const vSpecial = Folders.browseFolder(items, "/Videos/Ação 100% #1/", { sort: "name" });
    eq(vSpecial.videos.map(x => x.title), ["Ep 2", "Ep 10"]);
    eq(vSpecial.subfolders.length, 0);

    // Search inside open folder and below
    const vSearch = Folders.browseFolder(items, "/Videos/Trips", { query: "beta" });
    eq(vSearch.videos.length, 0);
    eq(vSearch.subfolders.map(s => [s.name, s.count]), [["2025", 1]]);

    // Two roots where one contains the other
    const roots = ["/Videos/", "/Videos/Trips"];
    assert.strictEqual(Folders.outermostRoot("/Videos/Trips/2025", roots), "/Videos");
    assert.strictEqual(Folders.parentFolder("/Videos/Trips/2025", roots), "/Videos/Trips");
    assert.strictEqual(Folders.parentFolder("/Videos/Trips", roots), "/Videos");
    assert.strictEqual(Folders.parentFolder("/Videos", roots), "");
    eq(Folders.breadcrumbs("/Videos/Trips/2025", roots).map(b => b.label), ["Videos", "Trips", "2025"]);

    // Performance: 5000 items under 20 ms
    const big = [];
    for (let i = 0; i < 5000; i++) {
        big.push({
            path: `/Videos/Sub${i % 20}/Deep${i % 5}/v${i}.mp4`,
            title: `Video ${i}`,
            folder: `/Videos/Sub${i % 20}/Deep${i % 5}`,
            mtime: i,
            dur: 60 + (i % 600),
            thumb: i % 3 === 0 ? `/t/${i}.jpg` : ""
        });
    }
    const t0 = Date.now();
    const res = Folders.browseFolder(big, "/Videos", { sort: "recent" });
    const dt = Date.now() - t0;
    assert.strictEqual(res.subfolders.length, 20);
    assert.strictEqual(res.totalMatches, 5000);
    assert.ok(dt < 20, `Expected <20ms for 5000 items, got ${dt}ms`);
});

console.log(`ALL ${passed} LOGIC TESTS PASSED`);
