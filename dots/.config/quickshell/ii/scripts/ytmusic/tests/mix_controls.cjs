// Exercise the JS handlers behind MPRIS without starting Quickshell or D-Bus.
const fs = require("node:fs");
const vm = require("node:vm");
const path = require("node:path");
const assert = require("node:assert/strict");
const read = file => fs.readFileSync(path.join(__dirname, "../../../apps/music", file), "utf8");
const QueueLogic = {};
vm.runInNewContext(read("MusicQueueLogic.js").replace(".pragma library", ""), QueueLogic);

const rows = ["a", "b", "c", "d"].map((videoId, i) => ({
    uid: String(i), videoId, sourceId: "pl", sourceKind: "local", durationMs: 120000
}));
const queueModel = {
    get: i => rows[i], get count() { return rows.length; },
    move: (i, j) => rows.splice(j, 0, ...rows.splice(i, 1))
};
const calls = [];
const MusicStore = {volume: 0.5, backend: {
    started: true, stop() { calls.push({op: "stopNormal"}); },
    call(req, cb) { calls.push(req); cb({ok: true}); },
    setVolume(value, cb) { cb(); }
}};
const MusicPlayer = {
    current: rows[0], currentIndex: 0, positionMs: 32500, durationMs: 120000,
    state: "playing", queueSerial: 1, queue: queueModel, hasTrack: true,
    repeatMode: "off", canNext: true, windowHead: [], windowTail: [],
    originalQueueOrder: [], shuffled: false, queueVersion: 0, _seekGuardSerial: 0,
    seekEndGuardMs: 250, seekRequested() {}, runQueueOp: fn => fn(() => {}),
    get isPlaying() { return this.state === "playing"; }
};
const MusicMix = {
    available: true, daemonReady: true,
    stateOf: () => ({}), request(req, cb) { calls.push(req); if (cb) cb({ok: true, data: {}}); }
};
function bind(file, root, names) {
    const qml = read(file);
    const scope = {root, MusicMix, MusicStore, MusicPlayer, QueueLogic, queueModel};
    for (const name of names.split(" ")) {
        const start = qml.indexOf("    function " + name + "(");
        assert.notEqual(start, -1, name);
        const fn = qml.slice(start, qml.indexOf("\n    }", start) + 6)
            .replace(/^.*$/m, line => line.replace(/: (?:string|int|real|bool|var|void)\b/g, ""));
        vm.runInNewContext(fn, scope);
        root[name] = scope[name];
    }
    return scope;
}
MusicMix.playback = {
    active: false, playbackSession: 0, _prepareTicket: 0, preparing: false, liveTempoScale: 1, liveDecks: [{}, {}], backend: MusicMix, playlists: MusicMix,
    preview: { stop() {}, reset() {} }
};
bind("mix/MixPlayback.qml", MusicMix.playback, "prepare cancelPrepare _handOver setRepeatOne playMixedCollection pausePlayback resumePlayback seekPlayback syncQueue stopPlayback");
bind("MusicPlayer.qml", MusicPlayer, "startMix restoreNormalQueue leaveMix queueRowsCopy syncMixEndMode _syncMixQueueIfActive _clearSeekGuard pause resume seek selectTrack next previous applyCurrentFromQueue toggleShuffle queueUids applyOrderToModel bumpQueueVersion cycleRepeat stop");
const bridge = bind("MusicMpris.qml", {}, "setShuffle setLoopStatus");
const source = read("MusicMpris.qml");
const handler = source.slice(source.indexOf("switch (msg.op)"), source.indexOf("\n                }", source.indexOf("switch (msg.op)")) + 18);
function command(op, value) {
    bridge.msg = {op, value};
    vm.runInNewContext(handler, bridge);
}
const last = op => calls.findLast(req => req.op === op);
MusicPlayer.startMix("pl", 0, MusicPlayer.positionMs, false);
// The normal player goes on until the mixer has the song.
assert.ok(calls.findIndex(c => c.op === "prepare") < calls.findIndex(c => c.op === "stopNormal"));
assert.equal(last("playQueue").startSec, 32.5);
command("pause");
assert.equal(MusicPlayer.state, "paused");
command("play");
assert.equal(MusicPlayer.state, "playing");
command("seek", 12700);
assert.equal(last("seek").value, 12.7);
command("shuffle", true);
command("shuffle", false);
assert.deepEqual(rows.map(t => t.videoId), ["a", "b", "c", "d"]);
command("next");
assert.equal(last("playQueue").startIndex, 1);
command("previous");
assert.equal(last("playQueue").startIndex, 0);
command("loop", "Playlist");
assert.equal(MusicPlayer.repeatMode, "all");
command("seek", 42100);
MusicPlayer.leaveMix();
assert.equal(last("queueRestore").ids.join(","), "a,b,c,d");
assert.equal(last("queueSelect").position, 42.1);
assert.equal(MusicMix.playback.active, false);
MusicPlayer.startMix("pl", 0, 5000, true);
assert.equal(last("playQueue").paused, true);
command("stop");
assert.equal(MusicPlayer.state, "idle");
assert.equal(MusicMix.playback.active, false);
// Exercise the same queue selection code that runs after analysisReady.
const MixLogic = {};
vm.runInNewContext(read("MusicMixLogic.js").replace(".pragma library", ""), MixLogic);
const selection = bind("MusicPlayer.qml", MusicPlayer, "improveNextMix");
selection.MixLogic = MixLogic;
const edge = (drive, vocal = 0, fade = 0) => ({drive, level: drive, motion: drive, vocal, fade});
const meta = {
    a: {bpm: 120, camelot: "8A", outroProfile: edge(0.08, 0, 0.95)},
    b: {bpm: 120, camelot: "8A", introProfile: edge(0.95, 0.8)},
    c: {bpm: 93, camelot: "3B", introProfile: edge(0.12)},
    d: {bpm: 120, camelot: "8A", introProfile: edge(0.80)}
};
rows.splice(0, rows.length, ...Object.keys(meta).map(videoId => ({uid: videoId, videoId})));
Object.assign(MusicPlayer, {currentIndex: 0, current: rows[0], mixChoice: 12, _placed: {},
    _autoRows: {}, recommendationUids: {}, _analyzeAhead() {}});
MusicStore.mixOrder = true;
MusicMix.analysis = {analysisOf: id => meta[id]};
Object.assign(MusicMix.playback, {active: true, inTransition: false, loadingTrack: false, nextMixStartMs: -1});
const state = {orderByHand: true};
MusicMix.stateOf = () => state;
MusicPlayer.improveNextMix();
assert.equal(rows[1].videoId, "b");
state.orderByHand = false;
state.transitions = [{mode: "custom", fromVideoId: "b", toVideoId: "c"}];
MusicPlayer.improveNextMix();
assert.equal(rows[1].videoId, "b");
state.transitions = [];
MusicPlayer.improveNextMix();
assert.equal(rows[1].videoId, "c");
meta.a.outroProfile = edge(0.95);
MusicPlayer.improveNextMix();
assert.equal(rows[1].videoId, "b");
console.log("Mixer controls passed");

// A playlist has one order, even if the live chooser likes the third row better.
const sync = bind("MusicPlayer.qml", MusicPlayer, "syncPlaylistOrder");
sync.MixLogic = MixLogic;
MusicMix._rawTracks = {};
bind("MusicMix.qml", MusicMix, "playlistOrderIds");
MusicMix.isMixEnabled = pid => pid === "pl";
MusicMix.playback.activePlaylistId = "pl";
meta.a.outroProfile = edge(0.08, 0, 0.95);
Object.assign(state, {mixEnabled: true, autoOrder: true, customOrder: ["a", "b", "c", "d"]});
for (const row of rows) Object.assign(row, {sourcePage: "playlist", sourceId: "pl"});
MusicPlayer.improveNextMix();
assert.equal(rows[1].videoId, "b");
state.customOrder = ["d", "a", "b", "c"];
MusicMix.playback.inTransition = true;
MusicPlayer.syncPlaylistOrder();
assert.equal(rows[0].videoId, "a");
MusicMix.playback.inTransition = false;
MusicPlayer.syncPlaylistOrder();
assert.equal(rows[MusicPlayer.currentIndex].uid, "a");
assert.equal(rows[MusicPlayer.currentIndex + 1].videoId, "b");
assert.equal(last("updateQueue").tracks.map(t => t.videoId).join(), state.customOrder.join());
assert.equal(last("updateQueue").currentIndex, 1);
MusicPlayer.shuffled = true;
state.customOrder = ["a", "b", "c", "d"];
MusicPlayer.syncPlaylistOrder();
assert.equal(rows[0].videoId, "d");
MusicPlayer.shuffled = false;
MusicPlayer._placed.d = true;
MusicPlayer.syncPlaylistOrder();
assert.equal(rows[0].videoId, "d");
assert.equal(MixLogic.bpmDiffInfo(172, 89).diff, 83);
assert.ok(MixLogic.pairReorderCost({...meta.a, bpm: 172}, {...meta.c, bpm: 89}) >
          MixLogic.pairReorderCost({...meta.a, bpm: 172}, {...meta.c, bpm: 163}));
console.log("Playlist order and deck sync passed");

{
    // The songs ahead line up one after the other, and what is settled stays.
    const Logic = {};
    vm.runInNewContext(read("MusicMixLogic.js").replace(".pragma library", ""), Logic);
    const meta = (bpm, camelot) => ({bpm, camelot, energyIn: 0.5, energyOut: 0.5});
    const here = meta(120, "8A"), ahead = [meta(90, "3B"), meta(128, "9A"), meta(122, "8A"), meta(126, "9A")];
    const order = Array.from(Logic.chainAhead(here, ahead));
    assert.equal(order.at(-1), 0);
    assert.deepEqual([...order].sort(), [0, 1, 2, 3]);
    assert.deepEqual(Array.from(Logic.chainAhead(here, order.map(i => ahead[i]))), [0, 1, 2, 3]);
    assert.deepEqual(Array.from(Logic.chainAhead(here, [null, ...ahead])), [0, 1, 2, 3, 4]);
    assert.deepEqual(Array.from(Logic.chainAhead(null, ahead)), [0, 1, 2, 3]);

    // Half time is a smaller step than the numbers say, but not none; a key the mix can repair
    // costs less than one it only guesses at.
    const edge = drive => ({drive, fade: 0, motion: 0.5, level: 0.5, vocal: 0, bodyDensity: 0.6, bodyBass: 0.6});
    const song = (bpm, camelot, more) => ({...meta(bpm, camelot), introProfile: edge(0.6), outroProfile: edge(0.6), ...more});
    const cost = (a, b) => Logic.pairReorderCost(a, b);
    assert.ok(cost(song(164, "8A"), song(82, "8A")) < cost(song(164, "8A"), song(120, "8A")));
    assert.ok(cost(song(164, "8A"), song(82, "8A")) > cost(song(164, "8A"), song(158, "8A")));
    assert.ok(cost(song(124, "8A"), song(124, "9A")) < cost(song(124, "8A"), song(124, "2A")));
    assert.ok(cost(song(124, "8A"), song(124, "2A")) < cost(song(124, "8A"), song(124, "2A", {keyConfidence: 0.2})));

    // Radio songs that go with nothing are not company for the one playing.
    const far = song(80, "3B"), near = song(125, "8A");
    assert.equal(Logic.nothingFits(song(124, "8A"), [far, far]), true);
    assert.equal(Logic.nothingFits(song(124, "8A"), [far, near]), false);
    assert.equal(Logic.nothingFits(song(124, "8A"), [far, null]), false);
    assert.equal(Logic.misfits(song(124, "8A"), [far, near, null]), 1);

    // Kicks: found where the bass jumps, placed on the mix, and how far those of B come after A's.
    const drums = (period, from) => {
        const low = [];
        for (let i = 0; i < 150 * 40; i++) { const t = (i / 150 - from) % period; low.push(i / 150 >= from ? 0.1 + 0.8 * Math.exp(-t * 9) : 0.1); }
        return {waveformLow: low, waveformFps: 150};
    };
    const kicks = Logic.kickTimes(drums(0.5, 1));
    assert.ok(Math.abs(kicks.length - 78) <= 1, String(kicks.length));
    assert.ok(kicks.every((t, i) => Math.abs(t - 1 - i * 0.5) < 0.015));
    assert.equal(Logic.kickTimes(null).length, 0);
    assert.equal(Logic.kickTimes({waveformLow: new Array(3000).fill(0.4), waveformFps: 150}).length, 0);
    const onA = Logic.kickPlaces(kicks, 9, 16, 0, -1, 1);
    const offset = cue => Logic.kickOffset(onA, Logic.kickPlaces(Logic.kickTimes(drums(0.5, 1)), cue, 16, 0, 0, 2), 16, 0.5);
    assert.equal(offset(5).ms, 0);
    assert.ok(Math.abs(offset(5 - 0.04).ms - 40) <= 2);         // B's kicks come late
    assert.ok(Math.abs(offset(5 + 0.03).ms + 30) <= 2);
    assert.equal(offset(5).steady, true);
    assert.equal(Logic.kickOffset(onA, [], 16, 0.5), null);
    // Another tempo drifts: moving B would not close it. A loop repeats its own kicks.
    assert.equal(Logic.kickOffset(onA, Logic.kickPlaces(Logic.kickTimes(drums(0.53, 1)), 5, 16, 0, 0, 2), 16, 0.5).steady, false);
    assert.equal(Logic.kickPlaces([9.01, 9.51, 10.01, 12.01], 9, 16, 1, 0, 1).length, 32);

    // Ids only: the names are the interface's.
    assert.equal(Logic.transitionDisplay({mode: "auto", preset_name: "auto", resolved_preset: "echo_drop", bars: 4}).style, "echo_drop");
    assert.equal(Logic.transitionDisplay({mode: "custom", preset_name: "auto", bars: 4}).style, "custom");
    assert.equal(Logic.transitionDisplay({mode: "none", bars: 0}).style, "no_transition");
}
