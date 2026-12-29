// node tests/relief_hits.cjs: which hits send a wave or spin the corners of the relief map.
const fs = require("fs"), path = require("path"), vm = require("vm"), assert = require("assert");
const file = path.join(__dirname, "../nowplaying/ReliefHits.js");
const lib = vm.createContext({ Math });
vm.runInContext(fs.readFileSync(file, "utf8").replace(".pragma library", ""), lib);

// 60 frames a second of 32 bands; shape(second) gives [bass, body, bright].
function play(seconds, shape) {
    const s = lib.create(), waves = [], spins = [];
    for (let i = 0; i < seconds * 60; i++) {
        const [bass, body, bright] = shape(i / 60);
        lib.hear(s, Array.from({ length: 32 }, (_, b) => b < 6 ? bass : b < 23 ? body : bright), 6);
        const got = lib.take(s);
        for (const force of got.hits) waves.push({ at: i / 60, force });
        if (waves.length) waves[waves.length - 1].force = Math.max(waves[waves.length - 1].force, got.growing);
        for (const force of got.brights) spins.push({ at: i / 60, force });
    }
    return { waves, spins };
}
const beat = (t, every, fall) => Math.exp(-(t % every) / fall);

let got = play(20, t => [0.04 + 0.03 * beat(t, 0.5, 0.1), 0.4, 0.2]);
assert.strictEqual(got.waves.length, 0, "a song with hardly any bass sends no waves");

got = play(20, t => [0.6 + 0.02 * Math.sin(t * 9), 0.3, 0.2]);
assert(got.waves.length <= 1, "a held bass is not a hit");

got = play(20, t => [0.85 * beat(t, 0.5, 0.12), 0.2, 0.1]);
assert(Math.abs(got.waves.length - 40) <= 2, "one wave a kick, got " + got.waves.length);

got = play(20, t => [(Math.floor(t / 0.5) % 2 ? 0.45 : 0.95) * beat(t, 0.5, 0.12), 0.25, 0.1]);
const mean = list => list.reduce((a, w) => a + w.force, 0) / list.length;
const late = got.waves.filter(w => w.at > 4);
const soft = late.filter(w => Math.floor(w.at / 0.5) % 2), hard = late.filter(w => !(Math.floor(w.at / 0.5) % 2));
assert(soft.length > 10 && hard.length > 10, "both kinds send waves");
assert(mean(hard) > mean(soft) * 1.8, `hard ${mean(hard)} against soft ${mean(soft)}`);

// Hats all along, then four sticks nearly alone, as in Everglades at 1:19.
const stick = t => t > 20 && t < 21.7;
got = play(24, t => stick(t) ? [0.02, 0.1, 0.12 + 0.7 * beat(t - 20, 0.43, 0.06)]
    : [0.5 * beat(t, 0.5, 0.12), 0.3, 0.2 + 0.14 * beat(t, 0.25, 0.05)]);
const sticks = got.spins.filter(w => stick(w.at));
assert.strictEqual(sticks.length, 4, "every stick spins the corners");
assert(sticks.every(w => w.force > 0.5), "and strongly");
assert(got.spins.filter(w => w.at > 3 && !stick(w.at)).length <= 1, "the usual hats do not");

// The spectrum shows the same stick at very different heights: a clear one brings the rest.
const heights = [0.7, 0.2, 0.18, 0.5];
got = play(24, t => stick(t) ? [0.02, 0.08, 0.06 + heights[Math.min(3, Math.floor((t - 20) / 0.43))] * beat(t - 20, 0.43, 0.06)]
    : [0.5 * beat(t, 0.5, 0.12), 0.3, 0.2 + 0.14 * beat(t, 0.25, 0.05)]);
assert.strictEqual(got.spins.filter(w => stick(w.at)).length, 4, "nor are the faint ones of a row lost");

// A song that opens with four sticks and nothing else.
got = play(2, t => t > 0.1 && t < 1.8 ? [0, 0.02, 0.7 * beat(t - 0.1, 0.43, 0.06)] : [0, 0, 0]);
assert.strictEqual(got.spins.length, 4, "sticks that open the song");
console.log("relief hits: ALL PASS");
