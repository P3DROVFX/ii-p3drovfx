pragma ComponentBehavior: Bound
import QtQuick
import qs.music
import "ReliefHits.js" as ReliefHits

// The map of the relief Now Playing (shaders/relief.frag): a contour field in the theme colour
// that drifts and breathes with the music, and the cover on its summit. While one song gives way
// to another there are two summits, and the colours of the second spread like ink from a corner
// (`spread`). It is drawn into a
// texture that changes only on step(), so other animations of the page cost it nothing; the
// same texture, blurred once, is what every ReliefGlass shows.
Item {
    id: root
    property var cover: null             // ReliefCover.texture
    property var cover2: root.cover
    property color baseColor2: root.baseColor
    property color inkColor2: root.inkColor
    property bool loading: false         // a cover is fading in
    property vector2d peak2: Qt.vector2d(0, 0)
    property real peakRadius2: 1
    property real focusRadius2: 1
    property real rise: 1                // height of each summit, 0 under the ground
    property real rise2: 0
    property real spread: 0
    property vector2d origin: Qt.vector2d(width, 0)
    property color baseColor: MusicStyle.reliefBase
    property color inkColor: MusicStyle.reliefInk
    property bool playing: false
    property var bands: []               // MusicSpectrum, 0..1
    property var levels: []              // MusicSpectrum.levels
    property bool heard: false
    // Where things are, in page pixels. The map takes them on the next step.
    property vector2d peak: Qt.vector2d(884, 330)
    property real peakRadius: 244
    property real focusRadius: 340
    // Rise-weighted active peak, matching relief.frag so downstream shaders never jump on settle().
    readonly property real _riseWeight: (root.rise + root.rise2) > 0.0001 ? root.rise2 / (root.rise + root.rise2) : 0
    readonly property vector2d activePeak: Qt.vector2d(
        root.peak.x + (root.peak2.x - root.peak.x) * root._riseWeight,
        root.peak.y + (root.peak2.y - root.peak.y) * root._riseWeight
    )
    readonly property real activePeakRadius: Math.max(1, root.peakRadius + (root.peakRadius2 - root.peakRadius) * root._riseWeight)
    property vector4d calm: Qt.vector4d(270, 372, 430, 260)
    property real footStart: height - 260
    property real grain: 1               // size of the land forms, grows with the page
    property bool ready: false
    property bool ticking: false         // step() is being called
    readonly property bool settling: root.pulse > 0.004 || root.beat > 0.004
        || root.bassHold > 0.004
        || root.lowMid > 0.004 || root.mid > 0.004 || root.high > 0.004
        || root.lowMidHit > 0.004 || root.midHit > 0.004 || root.highHit > 0.004
        || root.swells.y > 0 || root.swells.w > 0
        || root.swells2.y > 0 || root.swells2.w > 0
        || root.spinAim !== 0 || root.spinBlur > 0 || root.loading
    readonly property alias blurred: blurSource
    // How far the ink is over a place of the page (0..1), for what stands there.
    function wetAt(at: point): real {
        if (root.spread <= 0) return 0;
        const way = Math.hypot(at.x - root.origin.x, at.y - root.origin.y) / Math.max(1, Math.hypot(root.width, root.height));
        const x = Math.max(0, Math.min(1, (root.spread * 1.8 - 0.4 - way + 0.07) / 0.14));
        return x * x * (3 - 2 * x);
    }
    function blend(a: color, b: color, t: real): color {
        return t <= 0 ? a : t >= 1 ? b : Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1);
    }

    // What the map hears: `level` and `pulse` (bass) are slow, `beat` is each hit, up at once
    // and gone before the next. Each bass hit also sends a swell outwards from the cover, as big as
    // the hit, and the few bright hits that stand out (ReliefHits.js) spin the four corners.
    // Beyond bass, the remaining frequency bands drive independent motion: low-mids (groove/sway),
    // mids (vocals/melody swirl), highs (hi-hats/air shimmer), plus 8 spatial spectrum zones.
    property real level: 0
    property real pulse: 0
    property real beat: 0
    property real lowMid: 0
    property real mid: 0
    property real high: 0
    property real centroid: 0
    property real lowMidHit: 0
    property real midHit: 0
    property real highHit: 0
    property real flux: 0
    property real drive: 0             // 0..1 adaptive musical pace/intensity (low in slow ballads, high in energetic songs)
    property real bassHold: 0          // 0..1 sustained heavy sub-bass (long multi-second 808s vs short kicks)
    property real subPhase: 0          // 0..2*PI continuous slow pressure wave phase for sustained sub-bass
    property real bassFlow: 0          // 0..5 continuous outward contour-line emission phase (wraps mod 5)
    property real radialFlow: 0        // monotonic outward pattern travel (never snaps back; births new islands from cover)
    property real _bassHoldSec: 0
    property real time: 4.2
    property real hiTime: 0
    property vector4d swells: Qt.vector4d(0, 0, 0, 0)      // radius, height; radius, height (slots 0 & 1)
    property vector4d swells2: Qt.vector4d(0, 0, 0, 0)     // radius, height; radius, height (slots 2 & 3)
    property vector2d bassSustain: Qt.vector2d(0, 0)       // bassHold, subPhase
    property vector4d bandsEnergy: Qt.vector4d(0, 0, 0, 0) // lowMid, mid, high, centroid
    property vector4d bandsHit: Qt.vector4d(0, 0, 0, 0)    // lowMidHit, midHit, highHit, flux
    property vector4d phases: Qt.vector4d(0, 0, 0, 0)      // groove, melody, shimmer, driftAngle
    property vector4d specA: Qt.vector4d(0, 0, 0, 0)       // 4 low..low-mid zones
    property vector4d specB: Qt.vector4d(0, 0, 0, 0)       // 4 mid..high zones
    property vector4d swellForce: Qt.vector4d(0, 0, 0, 0)  // 0..1, the hit behind each of the four
    property int swellSlot: 3                              // the last one sent
    property int sinceSwell: 99
    readonly property var _hits: ReliefHits.create()
    // The corners: how far they are turned, where they are being flung to, and the smear of it.
    property real spin: 0
    property real spinAim: 0
    property real spinBlur: 0
    function follow(from: real, to: real): real {
        return from + (to - from) * (to > from ? MusicStyle.reliefAttack : MusicStyle.reliefRelease);
    }
    function smoothBand(from: real, to: real, attack: real, release: real): real {
        return from + (to - from) * (to > from ? attack : release);
    }
    // Hits are looked for in every frame of the spectrum (60 a second), not only in the ones
    // the map is drawn in: each frequency region compares its 50 ms rise against its own
    // running baseline and peak, so acoustic melodies and crisp hi-hats dance as vividly as bass.
    property var past: []
    property real _rawLowMidHit: 0
    property real _usualLowMid: 0
    property real _strongestLowMid: 0.16
    property real _rawMidHit: 0
    property real _usualMid: 0
    property real _strongestMid: 0.16
    property real _rawHighHit: 0
    property real _usualHigh: 0
    property real _strongestHigh: 0.16
    property real _rawFlux: 0
    property real _rawPunch: 0
    property var _zones: [0, 0, 0, 0, 0, 0, 0, 0]
    onBandsChanged: {
        if (!root.playing || !root.heard) return;
        ReliefHits.hear(root._hits, root.levels.length ? root.levels : root.bands, MusicStyle.reliefBassBands);
        const now = root.bands, n = now.length;
        const lowEnd = Math.min(n, MusicStyle.reliefBassBands);
        const lowMidEnd = Math.min(n, Math.max(lowEnd + 1, Math.round(n * 0.41)));
        const midEnd = Math.min(n, Math.max(lowMidEnd + 1, Math.round(n * 0.69)));
        const before = root.past.length > 1 ? root.past[0] : null;
        root.past = root.past.slice(-1).concat([now]);
        if (!before || before.length !== n || lowEnd === 0) return;

        let bassR = 0, lowMidR = 0, midR = 0, highR = 0, allR = 0;
        for (let i = 0; i < n; i++) {
            const r = Math.max(0, now[i] - before[i]);
            allR += r;
            if (i < lowEnd) bassR += r;
            else if (i < lowMidEnd) lowMidR += r;
            else if (i < midEnd) midR += r;
            else highR += r;
        }

        const lmRise = lowMidR / Math.max(1, lowMidEnd - lowEnd);
        root._usualLowMid += (lmRise - root._usualLowMid) * 0.025;
        root._strongestLowMid = Math.max(lmRise, root._strongestLowMid * 0.995, 0.16);
        const lmFloor = root._usualLowMid * 1.28;
        root._rawLowMidHit = Math.max(root._rawLowMidHit, Math.min(1, Math.max(0, (lmRise - lmFloor) / Math.max(0.04, root._strongestLowMid - lmFloor))));

        const mRise = midR / Math.max(1, midEnd - lowMidEnd);
        root._usualMid += (mRise - root._usualMid) * 0.025;
        root._strongestMid = Math.max(mRise, root._strongestMid * 0.995, 0.16);
        const mFloor = root._usualMid * 1.30;
        root._rawMidHit = Math.max(root._rawMidHit, Math.min(1, Math.max(0, (mRise - mFloor) / Math.max(0.04, root._strongestMid - mFloor))));

        const hRise = highR / Math.max(1, n - midEnd);
        root._usualHigh += (hRise - root._usualHigh) * 0.03;
        root._strongestHigh = Math.max(hRise, root._strongestHigh * 0.994, 0.16);
        const hFloor = root._usualHigh * 1.30;
        root._rawHighHit = Math.max(root._rawHighHit, Math.min(1, Math.max(0, (hRise - hFloor) / Math.max(0.04, root._strongestHigh - hFloor))));

        // Un-normalized percussive punch: stays low in slow, reverberant ballads even when mids are loud,
        // and rises cleanly in rhythmic/energetic songs with frequent sharp attacks.
        const punch = 0.55 * (bassR / lowEnd) + 0.30 * ((lowMidR + midR) / Math.max(1, midEnd - lowEnd)) + 0.15 * (highR / Math.max(1, n - midEnd));
        root._rawPunch = Math.max(root._rawPunch, punch);
        root._rawFlux = Math.max(root._rawFlux, Math.min(1, (allR / Math.max(1, n)) * 3.8));
    }
    function step(): void {
        const heard = root.playing && root.heard ? root.bands : [];
        const n = heard.length;
        const lowEnd = Math.min(n, MusicStyle.reliefBassBands);
        const subEnd = Math.min(lowEnd, 4);
        const lowMidEnd = Math.min(n, Math.max(lowEnd + 1, Math.round(n * 0.41)));
        const midEnd = Math.min(n, Math.max(lowMidEnd + 1, Math.round(n * 0.69)));

        let sub = 0, bass = 0, lowMidRaw = 0, midRaw = 0, highRaw = 0, all = 0, weighted = 0;
        const zoneSum = [0, 0, 0, 0, 0, 0, 0, 0];
        const zoneCnt = [0, 0, 0, 0, 0, 0, 0, 0];
        for (let i = 0; i < n; i++) {
            const v = heard[i];
            all += v;
            weighted += v * i;
            if (i < subEnd) sub += v;
            if (i < lowEnd) bass += v;
            else if (i < lowMidEnd) lowMidRaw += v;
            else if (i < midEnd) midRaw += v;
            else highRaw += v;
            const zi = Math.min(7, Math.floor(i * 8 / n));
            zoneSum[zi] += v;
            zoneCnt[zi]++;
        }
        // The bands are measured against themselves: without this a song with no bass had plenty.
        const depth = ReliefHits.depth(root._hits);
        sub = subEnd > 0 ? Math.min(1, sub / subEnd) * depth : 0;
        bass = lowEnd > 0 ? Math.min(1, bass / lowEnd) * depth : 0;
        lowMidRaw = lowMidEnd > lowEnd ? Math.min(1, lowMidRaw / (lowMidEnd - lowEnd)) : 0;
        midRaw = midEnd > lowMidEnd ? Math.min(1, midRaw / (midEnd - lowMidEnd)) : 0;
        highRaw = n > midEnd ? Math.min(1, highRaw / (n - midEnd)) : 0;
        const centroidRaw = all > 0.01 && n > 1 ? Math.min(1, weighted / (all * (n - 1))) : 0;
        all = n > 0 ? Math.min(1, all / n) : 0;

        const got = ReliefHits.take(root._hits);
        const hit = n > 0 ? Math.max(got.growing, ...got.hits, 0) : 0;
        const lmHit = n > 0 ? root._rawLowMidHit : 0;
        const mHit = n > 0 ? root._rawMidHit : 0;
        const hHit = n > 0 ? root._rawHighHit : 0;
        const flx = n > 0 ? root._rawFlux : 0;
        const punch = n > 0 ? root._rawPunch : 0;
        root._rawLowMidHit = 0;
        root._rawMidHit = 0;
        root._rawHighHit = 0;
        root._rawFlux = 0;
        root._rawPunch = 0;

        // Smooth musical pace/drive: adapts over ~1-2 seconds so slow ballads stay serene and flowing,
        // while energetic choruses and fast songs smoothly unlock full kinetic motion.
        const targetDrive = n > 0 ? Math.min(1, Math.max(0, (punch - 0.035) / 0.17)) : 0;
        root.drive = root.smoothBand(root.drive, targetDrive, 0.045, 0.018);
        const d = root.drive;

        root.beat = hit > root.beat ? root.beat + (hit - root.beat) * MusicStyle.reliefHitAttack : root.beat * MusicStyle.reliefHitDecay;
        root.lowMidHit = lmHit > root.lowMidHit ? root.lowMidHit + (lmHit - root.lowMidHit) * 0.68 : root.lowMidHit * 0.80;
        root.midHit = mHit > root.midHit ? root.midHit + (mHit - root.midHit) * 0.68 : root.midHit * 0.78;
        root.highHit = hHit > root.highHit ? root.highHit + (hHit - root.highHit) * 0.78 : root.highHit * 0.74;

        root.level = root.follow(root.level, Math.sqrt(all));
        root.pulse = root.follow(root.pulse, Math.sqrt(bass));
        // Softer smoothing in calm songs so mids breathe gracefully instead of jittering.
        root.lowMid = root.smoothBand(root.lowMid, Math.pow(lowMidRaw, 0.88), 0.14 + 0.18 * d, 0.06 + 0.05 * d);
        root.mid = root.smoothBand(root.mid, Math.pow(midRaw, 1.08), 0.14 + 0.20 * d, 0.06 + 0.06 * d);
        root.high = root.smoothBand(root.high, Math.pow(highRaw, 1.18), 0.24 + 0.24 * d, 0.09 + 0.08 * d);
        root.centroid = root.smoothBand(root.centroid, centroidRaw, 0.12, 0.06);
        root.flux = root.smoothBand(root.flux, flx, 0.35, 0.15);

        const nextZones = root._zones.slice();
        for (let z = 0; z < 8; z++) {
            const raw = zoneCnt[z] > 0 ? Math.min(1, zoneSum[z] / zoneCnt[z]) : 0;
            const exp = z < 4 ? 0.88 : (z < 6 ? 1.12 : 1.08);
            const target = Math.pow(raw, exp);
            const atk = (0.14 + 0.18 * d) + z * (0.018 + 0.02 * d);
            const rel = (0.05 + 0.04 * d) + z * 0.012;
            nextZones[z] = root.playing ? root.smoothBand(nextZones[z], target, atk, rel) : nextZones[z] * 0.89;
            if (!root.playing && nextZones[z] < 0.004) nextZones[z] = 0;
        }
        root._zones = nextZones;

        root.swell(n > 0 && got.hits.length > 0, hit);
        root.fling(n > 0 ? got.brights : []);
        const dt = MusicStyle.reliefTick / 1000;
        // Sustained heavy sub-bass detector: catches real sustained 808s (sub > 0.28 for >150 ms)
        // while staying quiet during soft/bassless passages.
        const held = root.playing ? Math.max(0, (sub - 0.28) / 0.52) : 0;
        if (held > 0.06)
            root._bassHoldSec = Math.min(2.2, root._bassHoldSec + dt * (0.80 + 1.10 * held));
        else
            root._bassHoldSec = Math.max(0, root._bassHoldSec - dt * 4.2);
        const targetHold = root.playing
            ? Math.min(1, Math.max(0, (root._bassHoldSec - 0.15) / 0.45)) * Math.min(1, sub * 1.22)
            : 0;
        root.bassHold = root.playing
            ? root.smoothBand(root.bassHold, targetHold, 0.16, 0.09)
            : (root.bassHold * 0.88 < 0.004 ? 0 : root.bassHold * 0.88);
        const strongPulse = Math.max(0, (root.pulse - 0.38) / 0.62);
        if (root.playing) {
            const tau = Math.PI * 2;
            root.subPhase = (root.subPhase + dt * (0.45 + 1.65 * root.bassHold + 0.40 * strongPulse)) % tau;
            // Controlled, bass-driven outward pattern bloom: almost still without strong bass,
            // smoothly and unmistakably pouring outward during sustained heavy bass and punchy kicks.
            root.bassFlow = (root.bassFlow + dt * (2.4 * root.bassHold + 2.8 * root.beat + 0.35 * strongPulse * strongPulse)) % 5.0;
            root.radialFlow += dt * (0.015 + 0.92 * root.bassHold + 1.15 * root.beat + 0.22 * strongPulse * strongPulse + 0.04 * root.mid);
            root.time += dt * MusicStyle.reliefSpeed
                * (1 + MusicStyle.reliefLevelBoost * root.level
                    + MusicStyle.reliefBeatBoost * root.beat * root.beat
                    + 1.2 * root.bassHold);
            root.hiTime += dt * (0.06 + (0.25 + 1.05 * d) * root.high + (0.35 + 1.35 * d) * root.highHit + 0.30 * root.flux * d);
            const p = root.phases;
            // Calm songs glide slowly like tides; energetic songs accelerate organically with `drive`.
            root.phases = Qt.vector4d(
                (p.x + dt * (0.12 + (0.35 + 1.45 * d) * root.lowMid + (0.3 + 1.2 * d) * root.lowMidHit + 0.75 * root.pulse * d)) % tau,
                (p.y + dt * (0.14 + (0.32 + 1.55 * d) * root.mid + (0.3 + 1.3 * d) * root.midHit + 0.45 * root.flux * d)) % tau,
                (p.z + dt * (0.22 + (0.65 + 3.6 * d) * root.high + (1.2 + 3.8 * d) * root.highHit + 0.85 * root.flux * d)) % tau,
                (p.w + dt * (0.05 + 0.25 * root.centroid * (0.35 + 0.65 * d) + 0.45 * root.flux * d + 0.16 * root.mid)) % tau
            );
        } else {
            root.pulse *= 0.92;         // the song stopped: settle within a second or so
            root.lowMid *= 0.90;
            root.mid *= 0.89;
            root.high *= 0.86;
            root.centroid *= 0.90;
            root.flux *= 0.86;
            root.drive *= 0.90;
            if (root.pulse < 0.004) root.pulse = 0;
            if (root.beat < 0.004) root.beat = 0;
            if (root.lowMid < 0.004) root.lowMid = 0;
            if (root.mid < 0.004) root.mid = 0;
            if (root.high < 0.004) root.high = 0;
            if (root.lowMidHit < 0.004) root.lowMidHit = 0;
            if (root.midHit < 0.004) root.midHit = 0;
            if (root.highHit < 0.004) root.highHit = 0;
            if (root.flux < 0.004) root.flux = 0;
            if (root.drive < 0.004) root.drive = 0;
        }
        root.bassSustain = Qt.vector2d(root.bassHold, root.subPhase);
        root.bandsEnergy = Qt.vector4d(root.lowMid, root.mid, root.high, root.centroid);
        root.bandsHit = Qt.vector4d(root.lowMidHit, root.midHit, root.highHit, root.flux);
        root.specA = Qt.vector4d(nextZones[0], nextZones[1], nextZones[2], nextZones[3]);
        root.specB = Qt.vector4d(nextZones[4], nextZones[5], nextZones[6], nextZones[7]);
        root.apply();
    }
    // A soft hit sends a low, thin ring that dies on the way; a hard one a tall and wide one that
    // runs to the edges. Four at once, so quick double kicks do not cancel each other.
    function swell(fresh: bool, hit: real): void {
        const radii = [root.swells.x, root.swells.z, root.swells2.x, root.swells2.z];
        const heights = [root.swells.y, root.swells.w, root.swells2.y, root.swells2.w];
        const forces = [root.swellForce.x, root.swellForce.y, root.swellForce.z, root.swellForce.w];
        for (let i = 0; i < 4; i++) {
            radii[i] += MusicStyle.reliefSwellSpeed * (0.85 + 0.75 * forces[i]);
            heights[i] *= root.playing ? 0.935 + 0.04 * forces[i] : 0.88;
            if (heights[i] < 0.01) heights[i] = 0;
        }
        root.sinceSwell++;
        const height = 0.2 + 1.1 * Math.pow(hit, 1.2);
        if (fresh && root.sinceSwell >= 2) {
            root.sinceSwell = 0;
            root.swellSlot = (root.swellSlot + 1) % 4;
            radii[root.swellSlot] = 0.72;
            heights[root.swellSlot] = height;
            forces[root.swellSlot] = hit;
        } else if (hit > forces[root.swellSlot] && root.sinceSwell < 6) {
            // Still rising when it was sent.
            heights[root.swellSlot] = Math.max(heights[root.swellSlot], height);
            forces[root.swellSlot] = hit;
        }
        root.swells = Qt.vector4d(radii[0], heights[0], radii[1], heights[1]);
        root.swells2 = Qt.vector4d(radii[2], heights[2], radii[3], heights[3]);
        root.swellForce = Qt.vector4d(forces[0], forces[1], forces[2], forces[3]);
    }
    // Each stick hit turns the rim of the page around its centre, once one way and once the other.
    // It glides there and stays; left alone it drifts back, too slowly to be seen as a pull.
    function fling(brights: var): void {
        for (const force of brights)
            root.spinAim = (root.spinAim > 0 ? -1 : 1) * MusicStyle.reliefSpin * (0.5 + 0.5 * force);
        const moved = (root.spinAim - root.spin) * 0.24;
        root.spin += moved;
        root.spinAim *= root.playing ? 0.985 : 0.9;
        root.spinBlur = Math.abs(moved) > 0.012 ? Math.abs(moved) * 0.45 : 0;
        if (Math.abs(root.spinAim) < 0.002 && Math.abs(root.spin) < 0.002) {
            root.spinAim = 0;
            root.spin = 0;
        }
    }
    // Everything that moves reaches the shader here, so one step is one drawing of the map.
    function apply(): void {
        field.time = root.time;
        field.hiTime = root.hiTime;
        field.drive = root.drive;
        field.pulse = root.pulse;
        field.beat = root.beat;
        field.swells = root.swells;
        field.swells2 = root.swells2;
        field.swellForce = root.swellForce;
        field.spin = root.spin;
        smear.arc = root.spinBlur;
        smear.peak = root.peak;
        smear.peakRadius = root.rise > 0 ? root.peakRadius * root.rise : 0.001;
        smear.peak2 = root.peak2;
        smear.peakRadius2 = root.rise2 > 0 ? Math.max(1, root.peakRadius2) * root.rise2 : 0.001;
        field.bassSustain = root.bassSustain;
        field.bassFlow = root.bassFlow;
        field.radialFlow = root.radialFlow;
        field.bandsEnergy = root.bandsEnergy;
        field.bandsHit = root.bandsHit;
        field.phases = root.phases;
        field.specA = root.specA;
        field.specB = root.specB;
        field.peak = root.peak;
        field.peakRadius = root.peakRadius;
        field.focusRadius = root.focusRadius;
        field.calm = root.calm;
        field.footStart = root.footStart;
        field.peak2 = root.peak2;
        field.peakRadius2 = Math.max(1, root.peakRadius2);
        field.focusRadius2 = Math.max(1, root.focusRadius2);
        field.rise = root.rise;
        field.rise2 = root.rise2;
        field.spread = root.spread;
        field.origin = root.origin;
        field.cover = root.cover;
        field.cover2 = root.cover2;
        field.baseColor = root.baseColor;
        field.inkColor = root.inkColor;
        field.baseColor2 = root.baseColor2;
        field.inkColor2 = root.inkColor2;
    }
    function moved(): void { if (!root.ticking) Qt.callLater(root.apply); }
    onPeakChanged: root.moved()
    onPeakRadiusChanged: root.moved()
    onFocusRadiusChanged: root.moved()
    onPeak2Changed: root.moved()
    onPeakRadius2Changed: root.moved()
    onFocusRadius2Changed: root.moved()
    onCalmChanged: root.moved()
    onFootStartChanged: root.moved()
    onSpreadChanged: root.moved()
    onRiseChanged: root.moved()
    onRise2Changed: root.moved()
    onCoverChanged: root.moved()
    onCover2Changed: root.moved()
    onBaseColorChanged: root.moved()
    onInkColorChanged: root.moved()
    onBaseColor2Changed: root.moved()
    onInkColor2Changed: root.moved()
    onTickingChanged: root.moved()
    Component.onCompleted: {
        root.ready = true;
        root.apply();
    }

    ShaderEffect {
        id: field
        anchors.fill: parent
        property var cover: null
        property var cover2: null
        property real time: 0
        property real hiTime: 0
        property real drive: 0
        property real pulse: 0
        property real beat: 0
        property vector4d swells
        property vector4d swells2: Qt.vector4d(0, 0, 0, 0)
        property vector4d swellForce: Qt.vector4d(0, 0, 0, 0)
        property real spin: 0
        property vector2d bassSustain: Qt.vector2d(0, 0)
        property real bassFlow: 0
        property real radialFlow: 0
        property vector4d bandsEnergy: Qt.vector4d(0, 0, 0, 0)
        property vector4d bandsHit: Qt.vector4d(0, 0, 0, 0)
        property vector4d phases: Qt.vector4d(0, 0, 0, 0)
        property vector4d specA: Qt.vector4d(0, 0, 0, 0)
        property vector4d specB: Qt.vector4d(0, 0, 0, 0)
        property real peakRadius: 1
        property real focusRadius: 1
        property real footStart: 0
        readonly property real grain: root.grain
        property vector2d resolution: Qt.vector2d(width, height)
        property vector2d peak
        property vector4d calm
        property color baseColor
        property color inkColor
        property color baseColor2
        property color inkColor2
        property vector2d peak2
        property vector2d origin
        property real peakRadius2: 1
        property real focusRadius2: 1
        property real rise: 1
        property real rise2: 0
        property real spread: 0
        fragmentShader: Qt.resolvedUrl("shaders/relief.frag.qsb")
    }
    ShaderEffectSource {
        id: page
        anchors.fill: parent
        sourceItem: field
        hideSource: true
        mipmap: true
        textureSize: Qt.size(Math.max(1, Math.ceil(root.width * Screen.devicePixelRatio * MusicStyle.reliefMapScale)),
            Math.max(1, Math.ceil(root.height * Screen.devicePixelRatio * MusicStyle.reliefMapScale)))
    }

    // The corners while the page swings, smeared along circles around its centre.
    ShaderEffect {
        id: smear
        anchors.fill: parent
        visible: arc > 0
        property var source: page
        property real arc: 0
        property real peakRadius: 1
        property real peakRadius2: 0.001
        property vector2d peak
        property vector2d peak2
        property vector2d resolution: Qt.vector2d(width, height)
        fragmentShader: Qt.resolvedUrl("shaders/reliefSpin.frag.qsb")
    }

    ShaderEffect {
        id: blur
        width: Math.max(1, Math.ceil(root.width / 8))
        height: Math.max(1, Math.ceil(root.height / 8))
        property var source: page
        property vector2d tap: Qt.vector2d(8 / Math.max(1, root.width), 8 / Math.max(1, root.height))
        fragmentShader: Qt.resolvedUrl("shaders/reliefBlur.frag.qsb")
    }
    ShaderEffectSource {
        id: blurSource
        width: blur.width
        height: blur.height
        sourceItem: blur
        hideSource: true
        visible: false
    }
}
