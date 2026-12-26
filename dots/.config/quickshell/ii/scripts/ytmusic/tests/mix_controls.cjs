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
    active: false, playbackSession: 0, backend: MusicMix, playlists: MusicMix,
    preview: { stop() {}, reset() {} }
};
bind("mix/MixPlayback.qml", MusicMix.playback, "setRepeatOne playMixedCollection pausePlayback resumePlayback seekPlayback syncQueue stopPlayback");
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
console.log("Mixer controls passed");
