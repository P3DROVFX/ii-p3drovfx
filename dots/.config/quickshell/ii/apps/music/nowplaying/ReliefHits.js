.pragma library
// What the relief map answers to: bass hits that are really there, and the few bright hits that
// stand out (sticks, a rim shot, a clap before the drop). It hears the spectrum as it is
// (MusicSpectrum.levels, 60 frames a second). In `bands` each band is measured against itself, so
// the faint bottom of a guitar or a voice looks as full as a kick.

function create() {
    return {
        lows: [], thuds: [], highs: [],
        heard: 0,                // frames
        loud: 0,                 // the whole sound, slowly
        lowTop: 0, thudTop: 0,     // the strongest of the last half minute or so
        held: 0, sinceBass: 99,  // frames the bass has been up; frames since its last hit
        bass: null,              // the hit being heard: { force, peak, age }
        lowSince: 9,             // the lowest the bass got since the last hit
        bright: null, sinceBright: 99, sinceStick: 999, row: 0,
        hits: [], growing: 0, brights: []
    };
}

function mean(values, from, to) {
    let sum = 0;
    for (let i = from; i < to; i++) sum += values[i];
    return to > from ? sum / (to - from) : 0;
}

function hear(s, levels, bassBands) {
    const n = levels.length;
    if (n < 8) return;
    const low = mean(levels, 0, bassBands), all = mean(levels, 0, n);
    // Quick to learn at first: a second into the song it already knows how loud it is.
    s.heard++;
    s.loud += (all - s.loud) * Math.max(1 / s.heard, all > s.loud ? 0.02 : 0.004);
    s.lowTop = Math.max(low, s.lowTop * 0.9995);
    // The body of a kick, 80 to 260 Hz.
    hearBass(s, low, mean(levels, 3, Math.round(n * 0.3)));
    // 2.5 to 9 kHz, and all that is under it.
    const split = Math.round(n * 0.72);
    hearBright(s, mean(levels, split, Math.round(n * 0.94)), mean(levels, 0, split));
}

const RISE = 0.13, HEIGHT = 0.3, CREEP = 0.003, THUD = 0.28, HELD = 0.5, JUMP = 0.8, ALONE = 4.8;

function hearBass(s, low, thud) {
    // A song without bass is measured against the rest of its sound, and stays without hits.
    const full = Math.max(s.lowTop, s.loud * 1.1, 0.1);
    const valley = Math.min(s.lowSince, s.lows.length ? Math.min.apply(null, s.lows) : low);
    s.lows = s.lows.slice(-4).concat([low]);
    s.sinceBass++;
    s.lowSince = Math.min(s.lowSince + full * CREEP, low);
    const rise = (low - valley) / full, height = low / full, share = low / Math.max(s.loud, 0.05);
    if (s.bass) {
        s.bass.age++;
        const force = forceOf(rise, height, share);
        if (low > s.bass.peak) {
            s.bass.peak = low;
            if (s.bass.age <= 8 && force > s.bass.force) {
                s.bass.force = force;
                s.growing = Math.max(s.growing, force);
            }
        }
        if (s.bass.age > 5 && low < s.bass.peak * 0.86) s.bass = null;
        else if (s.bass.age > 8) s.bass = null;
        if (!s.bass) s.lowSince = low;
        s.sinceBass = 0;
        return;
    }
    // Kicks over a bass that has not let go for a while do not raise it: their body tells them.
    s.held = height > HELD ? s.held + 1 : 0;
    s.thudTop = Math.max(thud, s.thudTop * 0.9995);
    const knock = s.thuds.length ? (thud - Math.min.apply(null, s.thuds)) / Math.max(s.thudTop, 0.1) : 0;
    s.thuds = s.thuds.slice(-4).concat([thud]);
    const over = s.held > 50 && s.sinceBass > 8 && knock > THUD;
    if ((rise < RISE || height < HEIGHT) && !over) return;
    s.bass = { force: forceOf(Math.max(rise, over ? knock * 0.6 : 0), height, share), peak: low, age: 0 };
    s.growing = 0;
    s.hits.push(s.bass.force);
}

// 0.08 (a soft pluck of the bass) to 1 (a full 808): how far it rose, how near it is to the
// strongest bass of the song, and how much of the whole sound it is.
function forceOf(rise, height, share) {
    const x = 0.3 * Math.min(1, rise) + 0.3 * height + 0.4 * Math.min(1, share / 3.2);
    const t = Math.max(0, Math.min(1, (x - 0.28) / 0.72));
    return 0.08 + 0.92 * t * t * (3 - 2 * t);
}

// Drumsticks: bright, sudden and with nothing under them. Four of them before a drop are 5 to 11
// times as loud up there as everything below; cymbals and voices rarely reach 4.
function hearBright(s, high, body) {
    const before = s.highs.length ? Math.min.apply(null, s.highs) : high;
    s.highs = s.highs.slice(-3).concat([high]);
    const jump = (high - before) / Math.max(s.loud, 0.14);
    const alone = high / Math.max(body, 0.02);
    s.sinceBright++;
    s.sinceStick++;
    if (s.bright) {
        s.bright.age++;
        // Only while it rises: what rings on after a cymbal is alone too.
        if (jump >= s.bright.jump) {
            s.bright.jump = jump;
            s.bright.alone = Math.max(s.bright.alone, alone);
        }
    } else if (jump > 0.2 && s.sinceBright > 3) {
        s.bright = { jump: jump, alone: alone, age: 0, shown: false };
    }
    if (!s.bright) return;
    if (!s.bright.shown) showStick(s);
    if (s.bright.age > 6) {
        s.bright = null;
        s.sinceBright = 0;
    }
}

function showStick(s) {
    const clear = s.bright.jump > JUMP && s.bright.alone > ALONE;
    // Sticks come in rows, and the spectrum shows the same stick three times lower when it falls
    // between two of its windows: after a clear one, the next three in time count too.
    const next = s.row > 0 && s.sinceStick > 14 && s.sinceStick < 40 && s.bright.jump > 0.35 && s.bright.alone > 1.7;
    if (!clear && !next) return;
    s.bright.shown = true;
    if (s.sinceStick < 12) return;
    s.row = clear ? 3 : s.row - 1;
    s.sinceStick = 0;
    s.brights.push(clear ? Math.min(1, 0.5 + s.bright.jump / 5) : 0.7);
}

// 0 when the song has no bass to speak of, 1 when it carries the sound.
function depth(s) {
    const d = Math.min(1, s.lowTop / Math.max(s.loud * 1.1, 0.1));
    return d * d;
}

// What was heard since the last time: new bass hits, how far the last one has grown, bright hits.
function take(s) {
    const out = { hits: s.hits, growing: s.growing, brights: s.brights };
    s.hits = [];
    s.growing = 0;
    s.brights = [];
    return out;
}
