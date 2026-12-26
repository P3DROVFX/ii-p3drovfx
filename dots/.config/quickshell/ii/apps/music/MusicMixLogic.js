.pragma library

// Pure JS helpers for ii-p3drovfx Music Mixer Pro (Schema v2 / Spotify Mix 2026):
// - Exact Phase 6 catalog (8 Volume sub-presets, 6 EQ sub-presets, 7 Bipolar Filter presets, 13 Macro presets)
// - Normalized curve evaluator (linear, smooth, cosine equal-power, step)
// - Quick pattern generators (Gate / Chopper & Wave / Zig-Zag synced to bars + snap)
// - Harmonic compatibility labels & custom-preserving transition helpers.

var ALLOWED_BARS = [0, 1, 2, 4, 8, 16, 32];

var SNAP_OPTIONS = [
    { id: "1bar", label: "1 bar",  beats: 4.0,   hint: "Imanta cada compás completo (4 beats)" },
    { id: "1/2",  label: "1/2",    beats: 2.0,   hint: "Imanta cada medio compás (2 beats)" },
    { id: "1/4",  label: "1/4",    beats: 1.0,   hint: "Imanta a cada pulso / negra (1 beat)" },
    { id: "1/8",  label: "1/8",    beats: 0.5,   hint: "Imanta a corcheas (1/2 beat)" },
    { id: "1/16", label: "1/16",   beats: 0.25,  hint: "Imanta a semicorcheas (1/4 beat)" },
    { id: "1/32", label: "1/32",   beats: 0.125, hint: "Imanta a fusas (1/8 beat, ideal bloques densos)" },
    { id: "free", label: "Libre",  beats: 0.0,   hint: "Movimiento continuo sin cuantización (minGap 0.0005)" }
];

var INTERP_MODES = [
    { id: "smooth", label: "Suave",   hint: "Curva S progresiva entre nodos" },
    { id: "linear", label: "Lineal",  hint: "Segmento recto entre nodos" },
    { id: "step",   label: "Escalón", hint: "Salto seco en escalón exacto al llegar al siguiente nodo" }
];

var BEATMATCH_MODES = [
    { id: "ramp",              label: "Auto Sync Rampa" },
    { id: "hold_a",            label: "Sostener BPM A" },
    { id: "half_double_smart", label: "Half/Double Smart" },
    { id: "off",               label: "OFF (Original)" }
];

var LOOP_BEATS_OPTIONS = [
    { id: 0,     label: "Off" },
    { id: 0.125, label: "1/8 beat" },
    { id: 0.25,  label: "1/4 beat" },
    { id: 0.5,   label: "1/2 beat" },
    { id: 1,     label: "1 beat" },
    { id: 2,     label: "2 beats" },
    { id: 4,     label: "4 beats" },
    { id: 8,     label: "8 beats" },
    { id: 16,    label: "16 beats" }
];

var SOFT_ENTRY_OPTIONS = [
    { id: 0.0,  label: "Off",      hint: "Sin rampa adicional al arranque de Pista B" },
    { id: 0.25, label: "1/4 beat", hint: "Entrada suave rápida (1/4 de pulso) al entrar Pista B" },
    { id: 0.5,  label: "1/2 beat", hint: "Entrada suave de medio pulso al entrar Pista B" },
    { id: 1.0,  label: "1 beat",   hint: "Entrada suave de 1 pulso con curva S al entrar Pista B" },
    { id: 2.0,  label: "2 beats",  hint: "Entrada suave progresiva de 2 pulsos al entrar Pista B" }
];

var FX_TYPES = [
    { id: "none",               label: "Ninguno",                      subdiv: 0.75 },
    { id: "reverb_out_center",  label: "Reverb salida central",        subdiv: 0.75 },
    { id: "reverb_cut_end",     label: "Reverb corte final",           subdiv: 0.75 },
    { id: "reverb_out_end",     label: "Reverb salida final",          subdiv: 0.75 },
    { id: "echo_12_cut_end",    label: "Eco 1/2 corte final",          subdiv: 0.5  },
    { id: "echo_12_out_end",    label: "Eco 1/2 salida final",         subdiv: 0.5  },
    { id: "echo_34_cut_end",    label: "Eco 3/4 corte final",          subdiv: 0.75 },
    { id: "echo_34_out_end",    label: "Eco 3/4 salida final",         subdiv: 0.75 },
    { id: "echo_1_cut_end",     label: "Echo 1 cut end (1 beat)",      subdiv: 1.0  },
    { id: "echo_1_out_end",     label: "Echo 1 out end (1 beat)",      subdiv: 1.0  },
    { id: "delay_12",           label: "Delay 1/2",                    subdiv: 0.5  },
    { id: "delay_34",           label: "Delay 3/4",                    subdiv: 0.75 },
    { id: "noise_out_end",      label: "Noise out end",                subdiv: 0.75 },
    { id: "volume_pump_18",     label: "Sube y Baja 1/8 (Pump)",       subdiv: 0.5  },
    { id: "volume_pump_116",    label: "Sube y Baja 1/16 (Pump)",      subdiv: 0.25 },
    { id: "volume_pump_1",      label: "Sube y Baja 1 beat (Pump)",    subdiv: 1.0  },
    { id: "volume_pump_12_inv", label: "Sube y Baja 1/2 (Invertido)",  subdiv: 0.5  },
    { id: "volume_pump_1_inv",  label: "Sube y Baja 1 beat (Invertido)", subdiv: 1.0 },
    { id: "roll_14",            label: "Loop 1/4 (Roll DJ)",           subdiv: 0.25 },
    { id: "roll_18",            label: "Subida 1/8 (Roll rápido)",     subdiv: 0.125 },
    { id: "flanger",            label: "Flanger (Barrido avión)",      subdiv: 0.5  },
    { id: "vinyl_brake",        label: "Freno Vinilo (Vinyl Brake)",   subdiv: 0.75 }
];

var FX_LEGACY_LABELS = {
    "reverb":      "Reverb",
    "echo":        "Echo (BPM)",
    "noise_sweep": "Noise Sweep"
};

function fxLabel(fxId) {
    var key = String(fxId || "none").toLowerCase();
    for (var i = 0; i < FX_TYPES.length; i++) {
        if (FX_TYPES[i].id === key) return FX_TYPES[i].label;
    }
    if (FX_LEGACY_LABELS[key]) return FX_LEGACY_LABELS[key];
    return "Ninguno";
}

function fxDefaultSubdiv(fxId) {
    var key = String(fxId || "none").toLowerCase();
    for (var i = 0; i < FX_TYPES.length; i++) {
        if (FX_TYPES[i].id === key) return FX_TYPES[i].subdiv || 0.75;
    }
    return 0.75;
}

function defaultFxCurve(fxId, isDeckA) {
    var key = String(fxId || "none").toLowerCase();
    if (key === "none") return [[0.0, 0.0], [1.0, 0.0]];
    if (key === "reverb_out_center") return [[0.0, 0.0], [0.5, 0.72], [1.0, 0.0]];
    if (key === "reverb_cut_end" || key === "echo_12_cut_end" || key === "echo_34_cut_end" || key === "echo_1_cut_end") {
        return [[0.0, 0.0, "linear"], [0.5, 0.0, "linear"], [1.0, 0.5]];
    }
    if (key === "reverb_out_end" || key === "echo_12_out_end" || key === "echo_34_out_end" || key === "echo_1_out_end") {
        return [[0.0, 0.0], [0.58, 0.36], [1.0, 0.78]];
    }
    if (key === "delay_12" || key === "delay_34") {
        return isDeckA
            ? [[0.0, 0.0], [0.45, 0.55], [0.92, 0.65], [1.0, 0.0]]
            : [[0.0, 0.55], [0.45, 0.25], [0.85, 0.0], [1.0, 0.0]];
    }
    if (key === "noise_out_end" || key === "noise_sweep") {
        return [[0.0, 0.0], [0.55, 0.18], [0.92, 0.82], [1.0, 0.0]];
    }
    if (key === "volume_pump_18" || key === "volume_pump_116" || key === "volume_pump_1" || key === "volume_pump_12_inv" || key === "volume_pump_1_inv") {
        return [[0.0, 0.0], [0.125, 1.0], [0.875, 1.0], [1.0, 0.0]];
    }
    if (key === "roll_14" || key === "roll_18") {
        return [[0.0, 0.0], [0.5, 1.0], [0.94, 1.0], [1.0, 0.0]];
    }
    if (key === "vinyl_brake") {
        return [[0.0, 0.0], [0.74, 0.0], [0.76, 1.0], [1.0, 1.0]];
    }
    if (key === "flanger") {
        return [[0.0, 0.0], [0.5, 0.65], [0.94, 0.80], [1.0, 0.0]];
    }
    return isDeckA
        ? [[0.0, 0.0], [0.55, 0.38], [0.92, 0.62], [1.0, 0.0]]
        : [[0.0, 0.45], [0.45, 0.20], [0.85, 0.0], [1.0, 0.0]];
}

var VOLUME_CURVES = [
    { id: "smooth_crossfade", label: "Smooth crossfade" },
    { id: "crossfade",        label: "Crossfade lineal" },
    { id: "overlap",          label: "Overlap" },
    { id: "fade_in_fade_out", label: "Fade in / Fade out" },
    { id: "cut_in_fade_out",  label: "Cut in / Fade out" },
    { id: "fade_in_cut_out",  label: "Fade in / Cut out" },
    { id: "fade_in_fast_out", label: "Fade in / Fast out" },
    { id: "center_cut",       label: "Center cut" },
    { id: "custom",           label: "Curva manual (Personalizado)" }
];

var EQ_CURVES = [
    { id: "none",            label: "None (Plano)" },
    { id: "center_bass",     label: "Center bass" },
    { id: "start_bass_swap", label: "Start bass swap" },
    { id: "end_bass_swap",   label: "End bass swap" },
    { id: "quick_bass_cut",  label: "Quick bass cut" },
    { id: "long_bass_cut",   label: "Long bass cut" },
    { id: "bass_fade_out",   label: "Bass fade out" },
    { id: "start_fade_out",  label: "Start fade out" },
    { id: "3_band_fade",     label: "3-band fade" },
    { id: "custom",          label: "Curva manual (Personalizado)" }
];

var FILTER_PATTERNS = [
    { id: "none",           label: "None (Bypass)" },
    { id: "lpf_out",        label: "LPF out (A arriba)" },
    { id: "lpf_in",         label: "LPF in (B abajo)" },
    { id: "hpf_out",        label: "HPF out (A arriba)" },
    { id: "hpf_in",         label: "HPF in (B abajo)" },
    { id: "lpf_in_hpf_out", label: "LPF in + HPF out" },
    { id: "lpf_in_lpf_out", label: "LPF in + LPF out" },
    { id: "hpf_in_hpf_out", label: "High pass in + High pass out" },
    { id: "hpf_in_lpf_out", label: "High pass in + Low pass out" },
    { id: "hpf_half_out",   label: "High-pass half out" },
    { id: "noise_out_end",  label: "Noise out end" }
];

// Kept for Live DJ Deck (MusicDjDeck.qml)
var LIVE_FX_PADS = [
    { id: "echo_34",     label: "Eco Rítmico",  sub: "Repite al compás",  icon: "graphic_eq" },
    { id: "reverb_wash", label: "Reverb",       sub: "Efecto estadio",    icon: "waves" },
    { id: "roll_14",     label: "Loop 1/4",     sub: "Tartamudeo DJ",     icon: "repeat" },
    { id: "roll_18",     label: "Subida 1/8",   sub: "Redoble rápido",    icon: "fast_forward" },
    { id: "flanger",     label: "Flanger",      sub: "Barrido avión",     icon: "air" },
    { id: "vinyl_brake", label: "Freno Vinilo", sub: "Apaga giradiscos",  icon: "album" }
];

var AUTO_REMIX_ARCS = [
    { id: "club",     label: "Club · Subida",     desc: "Warm-up progresivo hacia el pico de energía" },
    { id: "wave",     label: "Montaña rusa",      desc: "Alterna picos intensos y respiros atmosféricos" },
    { id: "harmonic", label: "Armónico puro",     desc: "Máxima suavidad en la rueda de Camelot y BPM" },
    { id: "chill",    label: "After · Cool-Down", desc: "Descenso suave con Echo Out y Reverb Wash" }
];

function deepClone(obj) {
    return JSON.parse(JSON.stringify(obj));
}

function isNoMix(tr) {
    if (!tr || typeof tr !== "object") return false;
    if (tr.bypass === true) return true;
    var mode = String(tr.mode || "").toLowerCase();
    var pname = String(tr.preset_name || tr.presetName || "").toLowerCase();
    return mode === "bypass" || pname === "no_mix";
}

// ── Normalized Curve Evaluator (instantaneous JS mirror of Python engine) ────

function _isCanonicalEqualPower(pts, rising) {
    if (!pts || pts.length !== 3) return false;
    var p0 = pts[0], p1 = pts[1], p2 = pts[2];
    if (Math.abs(p0[0] - 0.0) > 1e-3 || Math.abs(p1[0] - 0.5) > 1e-3 || Math.abs(p2[0] - 1.0) > 1e-3) return false;
    if (Math.abs(p1[1] - 0.707) > 0.005) return false;
    return rising
        ? (Math.abs(p0[1]) <= 1e-3 && Math.abs(p2[1] - 1.0) <= 1e-3)
        : (Math.abs(p0[1] - 1.0) <= 1e-3 && Math.abs(p2[1]) <= 1e-3);
}

function evalCurve(points, t, defaultInterp, fallback) {
    var fb = fallback !== undefined ? fallback : 0.5;
    if (!Array.isArray(points) || points.length === 0) return fb;
    var tc = Math.max(0.0, Math.min(1.0, Number(t)));
    var defI = String(defaultInterp || "smooth");

    if (defI === "cosine" && points.length === 3) {
        if (_isCanonicalEqualPower(points, false)) return Math.cos(Math.PI * 0.5 * tc);
        if (_isCanonicalEqualPower(points, true))  return Math.sin(Math.PI * 0.5 * tc);
    }
    if (tc <= Number(points[0][0])) return Math.max(0.0, Math.min(1.0, Number(points[0][1])));
    if (tc >= Number(points[points.length - 1][0])) return Math.max(0.0, Math.min(1.0, Number(points[points.length - 1][1])));

    for (var i = 0; i < points.length - 1; i++) {
        var t0 = Number(points[i][0]);
        var t1 = Number(points[i + 1][0]);
        if (tc < t0 || tc > t1) continue;
        var y0 = Number(points[i][1]);
        var y1 = Number(points[i + 1][1]);
        var seg = (points[i].length >= 3 && points[i][2]) ? String(points[i][2]) : defI;
        if (t1 <= t0 + 1e-9) return Math.max(0.0, Math.min(1.0, y1));
        if (seg === "step") return Math.max(0.0, Math.min(1.0, tc >= t1 - 1e-9 ? y1 : y0));
        var u = Math.max(0.0, Math.min(1.0, (tc - t0) / (t1 - t0)));
        var v;
        if (seg === "linear") v = y0 + (y1 - y0) * u;
        else if (seg === "cosine") v = y0 + (y1 - y0) * (0.5 * (1.0 - Math.cos(Math.PI * u)));
        else v = y0 + (y1 - y0) * (u * u * (3.0 - 2.0 * u));
        return Math.max(0.0, Math.min(1.0, v));
    }
    return Math.max(0.0, Math.min(1.0, Number(points[points.length - 1][1])));
}

// ── Phase 5 / Entrega B Curve Utilities & Range-Aware Pattern Generators ────

function sortCurveStable(points, fallbackY) {
    var fb = fallbackY !== undefined ? Number(fallbackY) : 0.5;
    if (!Array.isArray(points) || points.length === 0) {
        return [[0.0, fb], [1.0, fb]];
    }
    var indexed = [];
    for (var i = 0; i < points.length; i++) {
        var p = points[i];
        if (!Array.isArray(p) || p.length < 2) continue;
        var tx = Math.max(0.0, Math.min(1.0, Number(p[0])));
        var ty = Math.max(0.0, Math.min(1.0, Number(p[1])));
        if (isNaN(tx) || isNaN(ty)) continue;
        var rec = p.length >= 3 && p[2] ? [tx, ty, String(p[2])] : [tx, ty];
        indexed.push({ pt: rec, idx: i });
    }
    if (indexed.length === 0) return [[0.0, fb], [1.0, fb]];
    indexed.sort(function (a, b) {
        if (a.pt[0] !== b.pt[0]) return a.pt[0] - b.pt[0];
        return a.idx - b.idx;
    });
    var out = [];
    for (var j = 0; j < indexed.length; j++) out.push(indexed[j].pt);
    if (out.length === 1) return [[0.0, out[0][1]], [1.0, out[0][1]]];
    return out;
}

function cleanCurvePoints(tool, _isDeckA) {
    var kind = String(tool || "vol");
    if (kind === "vol") return [[0.0, 1.0], [1.0, 1.0]];
    if (kind === "fx") return [[0.0, 0.0], [1.0, 0.0]];
    return [[0.0, 0.5], [1.0, 0.5]];
}

function _roundT(v) {
    return Math.round(Math.max(0.0, Math.min(1.0, v)) * 100000) / 100000;
}

function _roundY(v) {
    return Math.round(Math.max(0.0, Math.min(1.0, v)) * 1000) / 1000;
}

function _sanitizeAscendingGap(pts, minGap) {
    var gap = minGap || 0.0005;
    var sorted = sortCurveStable(pts, 0.5);
    if (sorted.length < 2) return sorted;
    var out = [sorted[0].slice()];
    out[0][0] = 0.0;
    for (var i = 1; i < sorted.length - 1; i++) {
        var cur = sorted[i].slice();
        var prevT = out[out.length - 1][0];
        if (cur[0] <= prevT + gap * 0.5) continue;
        if (cur[0] >= 1.0 - gap * 0.5) continue;
        cur[0] = _roundT(cur[0]);
        out.push(cur);
    }
    var last = sorted[sorted.length - 1].slice();
    last[0] = 1.0;
    out.push(last);
    return out;
}

function mergeRangeIntoCurve(existingPts, generatedPts, tStart, tEnd, defInterp, fallbackY) {
    var s = _roundT(tStart);
    var e = _roundT(tEnd);
    var base = sortCurveStable(existingPts, fallbackY);
    if (s <= 0.0001 && e >= 0.9999) {
        return _sanitizeAscendingGap(generatedPts, 0.0005);
    }
    var before = [];
    var after = [];
    for (var i = 0; i < base.length; i++) {
        var pt = base[i];
        if (pt[0] < s - 1e-5) before.push(pt.slice());
        else if (pt[0] > e + 1e-5) after.push(pt.slice());
    }
    var yAfter = _roundY(evalCurve(base, e, defInterp || "smooth", fallbackY));
    var out = [];
    for (var b = 0; b < before.length; b++) out.push(before[b]);
    if (out.length === 0) out.push([0.0, _roundY(evalCurve(base, 0.0, defInterp || "smooth", fallbackY))]);
    for (var g = 0; g < generatedPts.length; g++) {
        var gp = generatedPts[g].slice();
        if (gp[0] >= e - 1e-5 && e < 0.9999) continue;
        out.push(gp);
    }
    if (e < 0.9999) {
        // Restore existing curve cleanly right at tEnd so bars after range stay untouched!
        var restoreSeg = after.length > 0 && after[0].length >= 3 ? after[0][2] : (defInterp || "smooth");
        out.push([e, yAfter, restoreSeg]);
    } else if (generatedPts.length > 0) {
        out.push(generatedPts[generatedPts.length - 1].slice());
    }
    for (var a = 0; a < after.length; a++) out.push(after[a]);
    if (out[out.length - 1][0] < 0.9999) {
        out.push([1.0, _roundY(evalCurve(base, 1.0, defInterp || "smooth", fallbackY))]);
    }
    return _sanitizeAscendingGap(out, 0.0005);
}

function _rangeWindow(bars, rangeStartBar, rangeEndBar) {
    var b = Math.max(1, Number(bars) || 4);
    var sb = Math.max(1, Math.min(b, Math.round(Number(rangeStartBar) || 1)));
    var eb = Math.max(sb, Math.min(b, Math.round(Number(rangeEndBar) || b)));
    return {
        bars: b,
        startBar: sb,
        endBar: eb,
        spanBars: eb - sb + 1,
        tStart: (sb - 1) / b,
        tEnd: eb / b,
        isFull: (sb === 1 && eb === b)
    };
}

function _rangeStepCount(spanBars, snapBeats, defaultBeats) {
    // Strictly lock rhythm/frequency to active Snap regardless of total bars (8/16/32 bars never stretch!).
    // When Snap is "Libre" (0), defaults to 1/4 = 1.0 beat.
    var totalBeats = Math.max(1.0, spanBars * 4.0);
    var sb = Number(snapBeats || 0);
    var stepBeats = sb > 0 ? sb : (defaultBeats !== undefined ? defaultBeats : 1.0);
    var raw = Math.round(totalBeats / Math.max(0.125, stepBeats));
    return Math.max(2, Math.min(1024, raw));
}

function generateGateChopper(bars, snapBeats, isDeckA, tool, rangeStartBar, rangeEndBar, existingPts, defInterp, invertPhase) {
    // Beat-synced square step pulses strictly guided by active Snap (1 bar..1/32; Libre -> 1/4 = 1 beat).
    // Supports exact 180-deg counter-phase via invertPhase so A & B alternate cleanly across full or partial ranges.
    var kind = String(tool || "vol");
    var rw = _rangeWindow(bars, rangeStartBar, rangeEndBar);
    var steps = _rangeStepCount(rw.spanBars, snapBeats, 1.0);
    var inv = (invertPhase !== undefined) ? Boolean(invertPhase) : (!isDeckA && rw.isFull);
    var pts = [];
    var spanT = rw.tEnd - rw.tStart;

    for (var i = 0; i < steps; i++) {
        var t = _roundT(rw.tStart + (i / steps) * spanT);
        var on = inv ? (i % 2 === 1) : (i % 2 === 0);
        var prog = i / steps;
        var y;
        if (kind === "eq") {
            y = on ? 0.5 : 0.0;
        } else if (kind === "filter") {
            y = on ? (isDeckA ? 0.86 : 0.14) : 0.5;
        } else if (kind === "fx") {
            var fxEnv = rw.isFull ? (isDeckA ? (0.45 + 0.35 * prog) : (0.75 - 0.45 * prog)) : 0.85;
            y = on ? _roundY(fxEnv) : 0.0;
        } else {
            var env = rw.isFull ? (isDeckA ? (1.0 - 0.45 * prog) : (0.55 + 0.45 * prog)) : 1.0;
            y = on ? _roundY(env) : 0.0;
        }
        pts.push([t, y, "step"]);
    }

    var endY;
    if (kind === "eq") endY = isDeckA ? 0.0 : 0.5;
    else if (kind === "filter") endY = 0.5;
    else if (kind === "fx") endY = 0.0;
    else endY = isDeckA ? 0.0 : 1.0;
    pts.push([_roundT(rw.tEnd), endY, "step"]);

    if (!rw.isFull && Array.isArray(existingPts) && existingPts.length >= 2) {
        var fb = kind === "vol" ? 1.0 : (kind === "fx" ? 0.0 : 0.5);
        return mergeRangeIntoCurve(existingPts, pts, rw.tStart, rw.tEnd, defInterp, fb);
    }
    return _sanitizeAscendingGap(pts, 0.0005);
}

function generateWaveZigZag(bars, snapBeats, tool, isDeckA, rangeStartBar, rangeEndBar, existingPts, defInterp, invertPhase) {
    // Rhythmic Wave / Zig-Zag strictly guided by active Snap (1 bar..1/32; Libre -> 1/4 = 1 beat).
    // Supports exact 180-deg counter-phase via invertPhase so A & B never go silent simultaneously.
    var kind = String(tool || "vol");
    var rw = _rangeWindow(bars, rangeStartBar, rangeEndBar);
    var steps = _rangeStepCount(rw.spanBars, snapBeats, 1.0);
    var inv = (invertPhase !== undefined) ? Boolean(invertPhase) : (!isDeckA);
    var pts = [];
    var spanT = rw.tEnd - rw.tStart;

    if (kind === "filter") {
        // Bipolar Filter zig-zag crossing 0.5: LPF (0.15) <-> HPF (0.85)
        for (var i = 0; i <= steps; i++) {
            var tf = _roundT(rw.tStart + (i / steps) * spanT);
            var yf;
            if (i === 0) yf = (rw.isFull && !isDeckA) ? 0.16 : 0.5;
            else if (i === steps) yf = (rw.isFull && isDeckA) ? 0.86 : 0.5;
            else {
                var hiF = inv ? (i % 2 === 0) : (i % 2 === 1);
                yf = hiF ? 0.85 : 0.15;
            }
            pts.push([tf, yf, "linear"]);
        }
    } else if (kind === "eq") {
        for (var e = 0; e <= steps; e++) {
            var te = _roundT(rw.tStart + (e / steps) * spanT);
            var ye;
            if (e === 0) ye = (rw.isFull && !isDeckA) ? 0.15 : 0.5;
            else if (e === steps) ye = (rw.isFull && isDeckA) ? 0.0 : 0.5;
            else {
                var hiE = inv ? (e % 2 === 0) : (e % 2 === 1);
                ye = hiE ? 0.74 : 0.16;
            }
            pts.push([te, ye, "linear"]);
        }
    } else if (kind === "fx") {
        for (var f = 0; f <= steps; f++) {
            var tfx = _roundT(rw.tStart + (f / steps) * spanT);
            var hiFx = inv ? (f % 2 === 0) : (f % 2 === 1);
            var yfx = (rw.isFull && (f === 0 || f === steps)) ? 0.0 : (hiFx ? 0.78 : 0.08);
            pts.push([tfx, yfx, "linear"]);
        }
    } else {
        for (var j = 0; j <= steps; j++) {
            var frac = j / steps;
            var tv = _roundT(rw.tStart + frac * spanT);
            var peak = inv ? (j % 2 === 1) : (j % 2 === 0);
            var yv;
            if (rw.isFull) {
                if (j === 0) yv = peak ? 1.0 : 0.0;
                else if (j === steps) yv = isDeckA ? 0.0 : 1.0;
                else {
                    var hiAmp = isDeckA ? (1.0 - 0.30 * frac) : (0.70 + 0.30 * frac);
                    yv = peak ? hiAmp : 0.08;
                }
            } else {
                yv = peak ? 1.0 : 0.05;
            }
            pts.push([tv, _roundY(yv), "linear"]);
        }
    }

    if (!rw.isFull && Array.isArray(existingPts) && existingPts.length >= 2) {
        var fb = kind === "vol" ? 1.0 : (kind === "fx" ? 0.0 : 0.5);
        return mergeRangeIntoCurve(existingPts, pts, rw.tStart, rw.tEnd, defInterp, fb);
    }
    return _sanitizeAscendingGap(pts, 0.0005);
}

function generateVolumePump(bars, snapBeats, isDeckA, tool, rangeStartBar, rangeEndBar, existingPts, defInterp, invertPhase) {
    // "Sube y Baja (Pump)" strictly guided by active Snap (1 bar..1/32; Libre -> 1/4 = 1 beat).
    // With invertPhase=true on Deck B, generates exact 180-deg counter-phase (A sounds / B ducks <-> A ducks / B sounds).
    var kind = String(tool || "vol");
    var rw = _rangeWindow(bars, rangeStartBar, rangeEndBar);
    var steps = _rangeStepCount(rw.spanBars, snapBeats, 1.0);
    var inv = Boolean(invertPhase);
    var pts = [];
    var spanT = rw.tEnd - rw.tStart;

    for (var i = 0; i < steps; i++) {
        var t = _roundT(rw.tStart + (i / steps) * spanT);
        var high = inv ? (i % 2 === 1) : (i % 2 === 0);
        var y;
        if (kind === "eq") y = high ? 0.5 : 0.05;
        else if (kind === "filter") y = high ? 0.82 : 0.18;
        else if (kind === "fx") y = high ? 0.90 : 0.0;
        else y = high ? 1.0 : 0.0;
        pts.push([t, y, "step"]);
    }
    var endY = kind === "vol" ? (isDeckA ? 0.0 : 1.0) : (kind === "fx" ? 0.0 : 0.5);
    pts.push([_roundT(rw.tEnd), endY, "step"]);

    if (!rw.isFull && Array.isArray(existingPts) && existingPts.length >= 2) {
        var fb = kind === "vol" ? 1.0 : (kind === "fx" ? 0.0 : 0.5);
        return mergeRangeIntoCurve(existingPts, pts, rw.tStart, rw.tEnd, defInterp, fb);
    }
    return _sanitizeAscendingGap(pts, 0.0005);
}

// Calibrated BipolarSVFFilter readout (LPF down to ~120-200 Hz, exact bypass at 0.50, HPF up to 7800 Hz)
function djFilterReadout(yVal) {
    var y = Math.max(0.0, Math.min(1.0, Number(yVal !== undefined ? yVal : 0.5)));
    var d = 2.0 * y - 1.0;
    var ad = Math.abs(d);
    if (ad <= 0.02 + 1e-6) {
        return { mode: "bypass", hz: 0, label: "Centro · Bypass (0.50)" };
    }
    function fmtHz(hz) {
        return hz >= 1000 ? ((hz / 1000).toFixed(1) + " kHz") : (hz + " Hz");
    }
    if (d < -0.02) {
        var hzLo = Math.round(20000.0 * Math.pow(120.0 / 20000.0, ad));
        return { mode: "lpf", hz: hzLo, label: "Bajo el agua · " + fmtHz(hzLo) };
    }
    var hzHi = Math.round(20.0 * Math.pow(7800.0 / 20.0, ad));
    return { mode: "hpf", hz: hzHi, label: "Sin bajo · " + fmtHz(hzHi) };
}

function applyDjFilterLevel(bars, yVal, rangeStartBar, rangeEndBar, existingPts, defInterp) {
    var y = Math.max(0.0, Math.min(1.0, Number(yVal)));
    if (Math.abs(y - 0.5) <= 0.022) y = 0.5;
    y = _roundY(y);
    var rw = _rangeWindow(bars, rangeStartBar, rangeEndBar);
    var pts = [[_roundT(rw.tStart), y, "smooth"], [_roundT(rw.tEnd), y, "smooth"]];
    if (!rw.isFull && Array.isArray(existingPts) && existingPts.length >= 2) {
        return mergeRangeIntoCurve(existingPts, pts, rw.tStart, rw.tEnd, defInterp || "smooth", 0.5);
    }
    return [[0.0, y], [1.0, y]];
}

function generateDjFilterSweep(bars, sweepKind, isDeckA, rangeStartBar, rangeEndBar, existingPts, defInterp) {
    // 1-click DJ Filter sweeps calibrated to BipolarSVFFilter (LPF ~200 Hz @ Y=0.05, HPF ~7.4 kHz @ Y=0.98)
    var kind = String(sweepKind || "lpf").toLowerCase();
    var rw = _rangeWindow(bars, rangeStartBar, rangeEndBar);
    var span = rw.tEnd - rw.tStart;
    var pts;
    if (kind === "lpf") {
        if (isDeckA) {
            pts = [
                [_roundT(rw.tStart), 0.5, "smooth"],
                [_roundT(rw.tStart + span * 0.40), 0.35, "smooth"],
                [_roundT(rw.tEnd), 0.05, "smooth"]
            ];
        } else {
            pts = [
                [_roundT(rw.tStart), 0.05, "smooth"],
                [_roundT(rw.tStart + span * 0.60), 0.35, "smooth"],
                [_roundT(rw.tEnd), 0.5, "smooth"]
            ];
        }
    } else {
        if (isDeckA) {
            pts = [
                [_roundT(rw.tStart), 0.5, "smooth"],
                [_roundT(rw.tStart + span * 0.42), 0.68, "smooth"],
                [_roundT(rw.tEnd), 0.98, "smooth"]
            ];
        } else {
            pts = [
                [_roundT(rw.tStart), 0.92, "smooth"],
                [_roundT(rw.tStart + span * 0.56), 0.66, "smooth"],
                [_roundT(rw.tEnd), 0.5, "smooth"]
            ];
        }
    }
    if (!rw.isFull && Array.isArray(existingPts) && existingPts.length >= 2) {
        return mergeRangeIntoCurve(existingPts, pts, rw.tStart, rw.tEnd, defInterp || "smooth", 0.5);
    }
    return _sanitizeAscendingGap(pts, 0.0005);
}

// ── Camelot Wheel & Tempo Compatibility ──────────────────────────────────────

function parseCamelot(code) {
    if (!code) return null;
    var m = String(code).trim().toUpperCase().match(/^(1[0-2]|[1-9])([AB])$/);
    if (!m) return null;
    return { num: parseInt(m[1], 10), letter: m[2] };
}

function camelotDistance(codeA, codeB) {
    var a = parseCamelot(codeA);
    var b = parseCamelot(codeB);
    if (!a || !b) return 2;
    var diff = Math.abs(a.num - b.num);
    var circ = Math.min(diff, 12 - diff);
    var sameMode = (a.letter === b.letter);
    if (circ === 0 && sameMode) return 0;
    if ((circ === 1 && sameMode) || (circ === 0 && !sameMode)) return 1;
    if ((circ === 2 && sameMode) || (circ === 1 && !sameMode)) return 2;
    return 5;
}

function harmonicCompatibilityLabel(codeA, codeB) {
    if (!parseCamelot(codeA) || !parseCamelot(codeB)) return "Sin clave";
    var d = camelotDistance(codeA, codeB);
    if (d <= 1) return "Armónico";
    if (d === 2) return "Cambio energía";
    return "Disonante";
}

function pairReorderCost(metaA, metaB) {
    // Exact Phase 4 Cost Matrix:
    // Cost(i, j) = 1.0 * min(|BPM_i - BPM_j|, |BPM_i - 2*BPM_j|, |BPM_i - 0.5*BPM_j|)
    //            + 6.0 * camelot_dist(i, j)
    //            + 8.0 * |energy_out(i) - energy_in(j)|
    var bpmA = Number(metaA && metaA.bpm || 0);
    var bpmB = Number(metaB && metaB.bpm || 0);
    var bpmDiff = 12.0;
    if (bpmA > 0 && bpmB > 0) {
        bpmDiff = Math.min(Math.abs(bpmA - bpmB), Math.abs(bpmA - 2.0 * bpmB), Math.abs(bpmA - 0.5 * bpmB));
    }
    var cDist = camelotDistance(metaA && metaA.camelot, metaB && metaB.camelot);
    var eOut = (metaA && metaA.energyOut !== undefined) ? Number(metaA.energyOut) : Number(metaA && metaA.energyAvg !== undefined ? metaA.energyAvg : 0.5);
    var eIn  = (metaB && metaB.energyIn  !== undefined) ? Number(metaB.energyIn)  : Number(metaB && metaB.energyAvg !== undefined ? metaB.energyAvg : 0.5);
    return 1.0 * bpmDiff + 6.0 * cDist + 8.0 * Math.abs(eOut - eIn);
}

function camelotCompatibility(codeA, codeB) {
    var a = parseCamelot(codeA);
    var b = parseCamelot(codeB);
    if (!a || !b) return 0.5;
    var d = camelotDistance(codeA, codeB);
    if (d === 0) return 1.0;
    if (d === 1) return a.letter === b.letter ? 0.92 : 0.88;
    if (d === 2) return a.letter !== b.letter ? 0.68 : 0.62;
    return 0.25;
}

function isHarmonicPair(codeA, codeB) {
    return camelotDistance(codeA, codeB) <= 1;
}

function effectiveBpmMatch(bpmA, bpmB) {
    var a = Number(bpmA || 0);
    var b = Number(bpmB || 0);
    if (!(a > 0) || !(b > 0)) return { a: a || 120, b: b || 120, diff: 0, rel: 0 };
    var cands = [b, b * 2.0, b * 0.5];
    var best = b;
    var bestRel = Math.abs(b - a) / Math.max(a, 1);
    for (var i = 1; i < cands.length; i++) {
        var r = Math.abs(cands[i] - a) / Math.max(a, 1);
        if (r < bestRel) { bestRel = r; best = cands[i]; }
    }
    var diff = Math.abs(best - a);
    var rel = diff / Math.max(a, 1);
    return { a: a, b: best, diff: diff, rel: rel };
}

function allowedBars(_bpmA, _bpmB) {
    return ALLOWED_BARS.slice();
}

function clampBars(bars, _bpmA, _bpmB) {
    var b = parseInt(bars, 10);
    if (isNaN(b)) return 8;
    if (ALLOWED_BARS.indexOf(b) >= 0) return b;
    var best = ALLOWED_BARS[0];
    for (var i = 1; i < ALLOWED_BARS.length; i++) {
        if (Math.abs(ALLOWED_BARS[i] - b) < Math.abs(best - b)) best = ALLOWED_BARS[i];
    }
    return best;
}

function applySavedOrder(tracks, customOrder) {
    var list = Array.isArray(tracks) ? tracks : [];
    if (!Array.isArray(customOrder) || customOrder.length === 0) return list.slice();

    var buckets = {};
    for (var i = 0; i < list.length; i++) {
        var vid = String(list[i] && list[i].videoId || "");
        if (!buckets[vid]) buckets[vid] = [];
        buckets[vid].push(list[i]);
    }

    var out = [];
    for (var j = 0; j < customOrder.length; j++) {
        var id = String(customOrder[j] || "");
        if (buckets[id] && buckets[id].length > 0) out.push(buckets[id].shift());
    }
    for (var k = 0; k < list.length; k++) {
        var rvid = String(list[k] && list[k].videoId || "");
        if (buckets[rvid] && buckets[rvid].length > 0) {
            var next = buckets[rvid].shift();
            if (next) out.push(next);
        }
    }
    return out;
}

function transitionKey(fromId, toId) {
    return String(fromId || "") + "->" + String(toId || "");
}

function findTransition(state, fromId, toId) {
    if (!state || !Array.isArray(state.transitions)) return null;
    for (var i = 0; i < state.transitions.length; i++) {
        var tr = state.transitions[i];
        var fid = tr ? String(tr.from_track_id || tr.fromVideoId || "") : "";
        var tid = tr ? String(tr.to_track_id || tr.toVideoId || "") : "";
        if (tr && fid === fromId && tid === toId) return tr;
    }
    return null;
}

function upsertTransition(transitions, nextTr) {
    var out = [];
    var replaced = false;
    var list = Array.isArray(transitions) ? transitions : [];
    var nFid = String(nextTr.from_track_id || nextTr.fromVideoId || "");
    var nTid = String(nextTr.to_track_id || nextTr.toVideoId || "");
    for (var i = 0; i < list.length; i++) {
        var tr = list[i];
        var fid = tr ? String(tr.from_track_id || tr.fromVideoId || "") : "";
        var tid = tr ? String(tr.to_track_id || tr.toVideoId || "") : "";
        if (tr && fid === nFid && tid === nTid) {
            out.push(nextTr);
            replaced = true;
        } else if (tr) {
            out.push(tr);
        }
    }
    if (!replaced) out.push(nextTr);
    return out;
}

var _V2_LABELS = {
    "auto": "Auto",
    "club_overlap": "Club Overlap",
    "sonic": "Club Overlap",
    "blend": "Blend",
    "rise": "Rise",
    "afterglow": "Afterglow",
    "echo_out": "Echo Out",
    "echo": "Echo Out",
    "drop_build": "Drop Build",
    "buildup": "Drop Build",
    "stutter_tease": "Stutter Tease",
    "surge": "Surge",
    "wave": "Wave",
    "melt": "Melt",
    "dissolve": "Dissolve",
    "slam": "Slam",
    "fade": "Fade",
    "brake": "Vinyl Brake",
    "no_transition": "Sin transición",
    "no_mix": "Sin mix",
    "custom": "Personalizado"
};

function transitionLabel(tr) {
    if (!tr) return "Auto";
    if (isNoMix(tr)) return "Sin mix";
    if (tr.mode === "none" || tr.preset_name === "no_transition" || tr.bars === 0) return "Sin transición";
    var name = String(tr.preset_name || tr.presetName || "auto").toLowerCase();
    if (tr.mode === "custom" && (name === "custom" || name === "auto")) return "Personalizado";
    if (_V2_LABELS[name]) return _V2_LABELS[name];
    return "Auto";
}

function formatBpm(bpm) {
    var n = Number(bpm || 0);
    if (!(n > 0)) return "";
    return Math.round(n) + " BPM";
}

function defaultTransitionObj(fromId, toId, analysisA, analysisB, macro) {
    var bpmA = Number(analysisA && analysisA.bpm || 120);
    var durA = Number(analysisA && analysisA.duration || 180);
    var base = deepClone(macro || {});
    var bars = 8;
    var barSec = (60.0 / Math.max(bpmA, 40.0)) * 4.0;
    var outCue = Number(analysisA && (analysisA.outroStartSec || analysisA.defaultOutCue));
    if (isNaN(outCue) || outCue <= 0) outCue = Math.max(0, durA - bars * barSec - 8);
    var inCue = Number(analysisB && analysisB.defaultInCue);
    if (isNaN(inCue) || inCue < 0) inCue = 0;
    return Object.assign({}, base, {
        schema_version: 2,
        from_track_id: String(fromId || ""),
        to_track_id: String(toId || ""),
        fromVideoId: String(fromId || ""),
        toVideoId: String(toId || ""),
        mode: "auto",
        bypass: false,
        preset_name: "auto",
        presetName: "auto",
        bars: bars,
        soft_entry_beats: 0.0,
        out_start_sec: Math.round(outCue * 1000) / 1000,
        in_start_sec: Math.round(inCue * 1000) / 1000,
        outCueSec: Math.round(outCue * 1000) / 1000,
        inCueSec: Math.round(inCue * 1000) / 1000,
        speed_override_a: 1.0,
        speed_override_b: 1.0,
        speedA: 1.0,
        speedB: 1.0
    });
}
