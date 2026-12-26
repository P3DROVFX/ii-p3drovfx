.pragma library

// Pure JS helpers for ii-p3drovfx Music Mixer Pro (Schema v2 / Spotify Mix 2026):
// - Exact Phase 6 catalog (8 Volume sub-presets, 6 EQ sub-presets, 7 Bipolar Filter presets, 13 Macro presets)
// - Normalized curve evaluator (linear, smooth, cosine equal-power, step)
// - Quick pattern generators (Gate / Chopper & Wave / Zig-Zag synced to bars + snap)
// - Phase 4 Smart Reorder (exact Cost Matrix + Nearest-Neighbor + Multi-Start + directed 2-opt)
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

var PRESETS = [
    { id: "auto",          label: "Auto",           desc: "Decisión inteligente según BPM, Camelot, energía y voces" },
    { id: "no_mix",        label: "Sin mix",        desc: "Desactiva la mezcla solo en este par: Pista A suena entera hasta el final" },
    { id: "club_overlap",  label: "Club Overlap",   desc: "Overlap largo con cambio de graves al centro y reverb sutil" },
    { id: "blend",         label: "Blend",          desc: "Overlap con mezcla suave de 3 bandas sin filtro" },
    { id: "rise",          label: "Rise",           desc: "Overlap con LPF de entrada, HPF de salida y cambio final de bajos" },
    { id: "afterglow",     label: "Afterglow",      desc: "Crossfade suave equal-power con cambio de graves al centro" },
    { id: "echo_out",      label: "Echo Out",       desc: "Eco 3/4 sincronizado al BPM con corte rápido de bajos" },
    { id: "drop_build",    label: "Drop Build",     desc: "Loop de 4 beats en A + HPF + flanger hacia el drop" },
    { id: "stutter_tease", label: "Stutter Tease",  desc: "Chops rítmicos de volumen y zig-zag bipolar LPF↔HPF" },
    { id: "surge",         label: "Surge",          desc: "Entrada enérgica con eco 1/2 y barrido de ruido" },
    { id: "wave",          label: "Wave",           desc: "Ondulación de filtro LPF con reverb atmosférica" },
    { id: "melt",          label: "Melt",           desc: "Fusión larga de 16 compases con LPF profundo y reverb" },
    { id: "dissolve",      label: "Dissolve",       desc: "Disolución etérea HPF + reverb wash" },
    { id: "slam",          label: "Slam",           desc: "Corte seco de 1 compás con cola de eco 1/2" },
    { id: "fade",          label: "Fade",           desc: "Fundido equal-power clásico sin beatmatch" },
    { id: "no_transition", label: "Sin transición", desc: "Corte limpio sin solapamiento (0 bars)" }
];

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

// ── Exact Phase 6 Sub-Preset & Macro-Preset Catalog ──────────────────────────

var VOLUME_SUBPRESETS = {
    "smooth_crossfade": { interp: "cosine", vol_a: [[0.0, 1.0], [0.5, 0.707], [1.0, 0.0]], vol_b: [[0.0, 0.0], [0.5, 0.707], [1.0, 1.0]] },
    "crossfade":        { interp: "linear", vol_a: [[0.0, 1.0], [1.0, 0.0]], vol_b: [[0.0, 0.0], [1.0, 1.0]] },
    "overlap":          { interp: "smooth", vol_a: [[0.0, 1.0], [0.78, 1.0], [1.0, 0.0]], vol_b: [[0.0, 0.0], [0.22, 1.0], [1.0, 1.0]] },
    "fade_in_fade_out": { interp: "smooth", vol_a: [[0.0, 1.0], [0.5, 0.45], [0.85, 0.0], [1.0, 0.0]], vol_b: [[0.0, 0.0], [0.15, 0.0], [0.5, 0.45], [1.0, 1.0]] },
    "cut_in_fade_out":  { interp: "smooth", vol_a: [[0.0, 1.0], [0.35, 0.75], [1.0, 0.0]], vol_b: [[0.0, 1.0], [1.0, 1.0]] },
    "fade_in_cut_out":  { interp: "smooth", vol_a: [[0.0, 1.0], [0.96, 1.0], [1.0, 0.0]], vol_b: [[0.0, 0.0], [0.68, 1.0], [1.0, 1.0]] },
    "fade_in_fast_out": { interp: "smooth", vol_a: [[0.0, 1.0], [0.70, 0.95], [0.88, 0.15], [1.0, 0.0]], vol_b: [[0.0, 0.0], [0.65, 1.0], [1.0, 1.0]] },
    "center_cut":       { interp: "step",   vol_a: [[0.0, 1.0], [0.5, 0.0], [1.0, 0.0]], vol_b: [[0.0, 0.0], [0.5, 1.0], [1.0, 1.0]] }
};

var EQ_SUBPRESETS = {
    "none": {
        a_low: [[0, 0.5], [1, 0.5]], a_mid: [[0, 0.5], [1, 0.5]], a_high: [[0, 0.5], [1, 0.5]],
        b_low: [[0, 0.5], [1, 0.5]], b_mid: [[0, 0.5], [1, 0.5]], b_high: [[0, 0.5], [1, 0.5]]
    },
    "center_bass": {
        a_low: [[0.0, 0.5], [0.47, 0.5], [0.53, 0.0], [1.0, 0.0]],
        b_low: [[0.0, 0.0], [0.47, 0.0], [0.53, 0.5], [1.0, 0.5]],
        a_mid: [[0.0, 0.5], [0.60, 0.42], [1.0, 0.22]],
        b_mid: [[0.0, 0.22], [0.40, 0.42], [1.0, 0.5]],
        a_high: [[0, 0.5], [1, 0.5]], b_high: [[0, 0.5], [1, 0.5]]
    },
    "start_bass_swap": {
        a_low: [[0.0, 0.5], [0.12, 0.0], [1.0, 0.0]],
        b_low: [[0.0, 0.0], [0.12, 0.5], [1.0, 0.5]],
        a_mid: [[0, 0.5], [1, 0.3]], b_mid: [[0, 0.35], [0.4, 0.5], [1, 0.5]],
        a_high: [[0, 0.5], [1, 0.5]], b_high: [[0, 0.5], [1, 0.5]]
    },
    "end_bass_swap": {
        a_low: [[0.0, 0.5], [0.85, 0.5], [0.92, 0.0], [1.0, 0.0]],
        b_low: [[0.0, 0.0], [0.85, 0.0], [0.92, 0.5], [1.0, 0.5]],
        a_mid: [[0, 0.5], [0.85, 0.4], [1, 0.25]], b_mid: [[0, 0.25], [0.6, 0.45], [1, 0.5]],
        a_high: [[0, 0.5], [1, 0.5]], b_high: [[0, 0.5], [1, 0.5]]
    },
    "quick_bass_cut": {
        a_low: [[0.0, 0.5], [0.24, 0.5], [0.26, 0.0], [1.0, 0.0]],
        b_low: [[0.0, 0.0], [0.24, 0.0], [0.26, 0.5], [1.0, 0.5]],
        a_mid: [[0, 0.5], [1, 0.5]], b_mid: [[0, 0.5], [1, 0.5]],
        a_high: [[0, 0.5], [1, 0.5]], b_high: [[0, 0.5], [1, 0.5]]
    },
    "long_bass_cut": {
        a_low: [[0.0, 0.5], [0.15, 0.44], [0.75, 0.0], [1.0, 0.0]],
        b_low: [[0.0, 0.0], [0.25, 0.0], [0.75, 0.5], [1.0, 0.5]],
        a_mid: [[0.0, 0.5], [0.70, 0.45], [1.0, 0.30]],
        b_mid: [[0.0, 0.30], [0.35, 0.46], [1.0, 0.5]],
        a_high: [[0, 0.5], [1, 0.5]], b_high: [[0, 0.5], [1, 0.5]]
    },
    "bass_fade_out": {
        a_low: [[0.0, 0.5], [0.85, 0.0], [1.0, 0.0]],
        b_low: [[0.0, 0.5], [1.0, 0.5]],
        a_mid: [[0, 0.5], [1, 0.5]], b_mid: [[0, 0.5], [1, 0.5]],
        a_high: [[0, 0.5], [1, 0.5]], b_high: [[0, 0.5], [1, 0.5]]
    },
    "start_fade_out": {
        a_low:  [[0.0, 0.5], [0.45, 0.15], [0.75, 0.0], [1.0, 0.0]],
        a_mid:  [[0.0, 0.5], [0.55, 0.28], [1.0, 0.0]],
        a_high: [[0.0, 0.5], [0.65, 0.35], [1.0, 0.05]],
        b_low:  [[0.0, 0.5], [1.0, 0.5]],
        b_mid:  [[0.0, 0.5], [1.0, 0.5]],
        b_high: [[0.0, 0.5], [1.0, 0.5]]
    },
    "3_band_fade": {
        a_high: [[0.0, 0.5], [0.55, 0.38], [1.0, 0.0]],
        b_high: [[0.0, 0.0], [0.40, 0.48], [1.0, 0.5]],
        a_mid:  [[0.0, 0.5], [0.45, 0.28], [0.82, 0.0], [1.0, 0.0]],
        b_mid:  [[0.0, 0.0], [0.20, 0.08], [0.55, 0.30], [1.0, 0.5]],
        a_low:  [[0.0, 0.5], [0.46, 0.50], [0.54, 0.0], [1.0, 0.0]],
        b_low:  [[0.0, 0.0], [0.46, 0.00], [0.54, 0.5], [1.0, 0.5]]
    }
};

var FILTER_SUBPRESETS = {
    "none":           { filter_a: [[0.0, 0.5], [1.0, 0.5]], filter_b: [[0.0, 0.5], [1.0, 0.5]] },
    "lpf_out":        { filter_a: [[0.0, 0.5], [0.35, 0.45], [1.0, 0.08]], filter_b: [[0.0, 0.5], [1.0, 0.5]] },
    "lpf_in":         { filter_a: [[0.0, 0.5], [1.0, 0.5]], filter_b: [[0.0, 0.12], [0.52, 0.5], [1.0, 0.5]] },
    "hpf_out":        { filter_a: [[0.0, 0.5], [0.40, 0.62], [1.0, 0.90]], filter_b: [[0.0, 0.5], [1.0, 0.5]] },
    "hpf_in":         { filter_a: [[0.0, 0.5], [1.0, 0.5]], filter_b: [[0.0, 0.85], [0.50, 0.5], [1.0, 0.5]] },
    "lpf_in_hpf_out": { filter_a: [[0.0, 0.5, "linear"], [0.5, 0.5, "linear"], [1.0, 0.98]], filter_b: [[0.0, 0.05, "linear"], [0.5, 0.5, "linear"], [1.0, 0.5]] },
    "lpf_in_lpf_out": { filter_a: [[0.0, 0.5], [0.45, 0.42], [1.0, 0.10]], filter_b: [[0.0, 0.12], [0.55, 0.5], [1.0, 0.5]] },
    "hpf_in_hpf_out": { filter_a: [[0.0, 0.5], [0.45, 0.68], [1.0, 0.92]], filter_b: [[0.0, 0.86], [0.55, 0.5], [1.0, 0.5]] },
    "hpf_in_lpf_out": { filter_a: [[0.0, 0.5], [0.45, 0.36], [1.0, 0.08]], filter_b: [[0.0, 0.86], [0.55, 0.5], [1.0, 0.5]] },
    "hpf_half_out":   { filter_a: [[0.0, 0.5], [0.50, 0.50], [1.0, 0.90]], filter_b: [[0.0, 0.5], [1.0, 0.5]] },
    "noise_out_end":  { filter_a: [[0.0, 0.5], [0.65, 0.62], [1.0, 0.92]], filter_b: [[0.0, 0.5], [1.0, 0.5]] }
};

var MACRO_PRESETS = {
    "fade": {
        bars: 4, beatmatch: "off", volume_preset: "smooth_crossfade", eq_preset: "none",
        filter_a: [[0, 0.5], [1, 0.5]], filter_b: [[0, 0.5], [1, 0.5]],
        fx_a: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] },
        fx_b: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] }
    },
    "blend": {
        bars: 8, beatmatch: "ramp", volume_preset: "overlap", eq_preset: "3_band_fade", filter_preset: "none",
        filter_a: [[0.0, 0.5], [1.0, 0.5]], filter_b: [[0.0, 0.5], [1.0, 0.5]],
        fx_a: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] },
        fx_b: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] }
    },
    "club_overlap": {
        bars: 16, beatmatch: "ramp", volume_preset: "overlap", eq_preset: "center_bass",
        filter_a: [[0.0, 0.5], [0.70, 0.5], [1.0, 0.78]], filter_b: [[0, 0.5], [1, 0.5]],
        fx_a: { type: "reverb", subdivision: 0.75, curve: [[0.0, 0.0], [0.75, 0.12], [1.0, 0.35]] },
        fx_b: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] }
    },
    "rise": {
        bars: 8, beatmatch: "ramp", volume_preset: "overlap", eq_preset: "end_bass_swap", filter_preset: "lpf_in_hpf_out",
        filter_a: [[0.0, 0.5, "linear"], [0.5, 0.5, "linear"], [1.0, 0.98]], filter_b: [[0.0, 0.05, "linear"], [0.5, 0.5, "linear"], [1.0, 0.5]],
        fx_a: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] },
        fx_b: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] }
    },
    "afterglow": {
        bars: 8, beatmatch: "ramp", volume_preset: "smooth_crossfade", eq_preset: "center_bass", filter_preset: "none",
        filter_a: [[0.0, 0.5], [1.0, 0.5]], filter_b: [[0.0, 0.5], [1.0, 0.5]],
        fx_a: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] },
        fx_b: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] }
    },
    "wave": {
        bars: 8, beatmatch: "ramp", volume_preset: "smooth_crossfade", eq_preset: "center_bass",
        filter_a: [[0.0, 0.5], [0.35, 0.28], [0.65, 0.38], [1.0, 0.12]], filter_b: [[0.0, 0.12], [0.35, 0.35], [0.65, 0.28], [1.0, 0.5]],
        fx_a: { type: "reverb", subdivision: 0.75, curve: [[0.0, 0.0], [0.5, 0.3], [1.0, 0.2]] },
        fx_b: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] }
    },
    "melt": {
        bars: 16, beatmatch: "ramp", volume_preset: "fade_in_fade_out", eq_preset: "3_band_fade",
        filter_a: [[0.0, 0.5], [0.5, 0.25], [1.0, 0.06]], filter_b: [[0.0, 0.08], [0.5, 0.36], [1.0, 0.5]],
        fx_a: { type: "reverb", subdivision: 0.75, curve: [[0.0, 0.0], [0.5, 0.35], [1.0, 0.65]] },
        fx_b: { type: "reverb", subdivision: 0.75, curve: [[0.0, 0.35], [0.45, 0.1], [1.0, 0.0]] }
    },
    "slam": {
        bars: 1, beatmatch: "off", volume_preset: "center_cut", eq_preset: "none",
        filter_a: [[0, 0.5], [1, 0.5]], filter_b: [[0, 0.5], [1, 0.5]],
        fx_a: { type: "echo", subdivision: 0.5, curve: [[0.0, 0.0], [0.45, 0.45], [0.55, 0.35], [1.0, 0.0]] },
        fx_b: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] }
    },
    "dissolve": {
        bars: 8, beatmatch: "ramp", volume_preset: "fade_in_fade_out", eq_preset: "quick_bass_cut",
        filter_a: [[0.0, 0.5], [0.4, 0.72], [1.0, 0.96]], filter_b: [[0.0, 0.18], [0.6, 0.45], [1.0, 0.5]],
        fx_a: { type: "reverb", subdivision: 0.75, curve: [[0.0, 0.0], [0.35, 0.4], [0.85, 0.8], [1.0, 0.6]] },
        fx_b: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] }
    },
    "surge": {
        bars: 4, beatmatch: "ramp", volume_preset: "cut_in_fade_out", eq_preset: "start_bass_swap",
        filter_a: [[0.0, 0.58], [0.6, 0.78], [1.0, 0.92]], filter_b: [[0.0, 0.72], [0.25, 0.5], [1.0, 0.5]],
        fx_a: { type: "echo", subdivision: 0.5, curve: [[0.0, 0.0], [0.5, 0.35], [1.0, 0.1]] },
        fx_b: { type: "noise_sweep", subdivision: 0.75, curve: [[0.0, 0.25], [0.2, 0.0], [1.0, 0.0]] }
    },
    "echo_out": {
        bars: 4, beatmatch: "ramp", volume_preset: "fade_in_fast_out", eq_preset: "quick_bass_cut",
        filter_a: [[0.0, 0.5], [0.5, 0.68], [1.0, 0.85]], filter_b: [[0, 0.5], [1, 0.5]],
        fx_a: { type: "echo", subdivision: 0.75, curve: [[0.0, 0.0], [0.45, 0.6], [0.85, 0.7], [1.0, 0.0]] },
        fx_b: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] }
    },
    "stutter_tease": {
        bars: 8, beatmatch: "ramp", eq_preset: "center_bass",
        vol_a: [[0.0, 1.0], [0.62, 1.0], [0.75, 0.0], [0.81, 0.85], [0.87, 0.0], [0.93, 0.7], [1.0, 0.0]],
        vol_b: [[0.0, 0.0], [0.124, 0.0], [0.125, 1.0], [0.187, 1.0], [0.188, 0.0], [0.249, 0.0], [0.25, 1.0], [0.312, 1.0], [0.313, 0.0], [0.499, 0.0], [0.5, 1.0], [1.0, 1.0]],
        filter_a: [[0.0, 0.5], [0.62, 0.5], [0.75, 0.85], [0.81, 0.15], [0.87, 0.85], [0.93, 0.2], [1.0, 0.9]],
        filter_b: [[0, 0.5], [1, 0.5]],
        fx_a: { type: "reverb", subdivision: 0.75, curve: [[0.0, 0.0], [0.6, 0.0], [1.0, 0.4]] },
        fx_b: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] }
    },
    "drop_build": {
        bars: 4, beatmatch: "ramp", volume_preset: "fade_in_cut_out", eq_preset: "end_bass_swap", loop_a_beats: 4,
        filter_a: [[0.0, 0.5], [0.5, 0.72], [0.95, 0.94], [1.0, 0.5]], filter_b: [[0, 0.5], [1, 0.5]],
        fx_a: { type: "flanger", subdivision: 0.75, curve: [[0.0, 0.0], [0.8, 0.55], [0.98, 0.7], [1.0, 0.0]] },
        fx_b: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] }
    },
    "no_transition": {
        bars: 0, beatmatch: "off", volume_preset: "center_cut", eq_preset: "none",
        filter_a: [[0, 0.5], [1, 0.5]], filter_b: [[0, 0.5], [1, 0.5]],
        fx_a: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] },
        fx_b: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] }
    },
    "no_mix": {
        bars: 0, beatmatch: "off", bypass: true, volume_preset: "center_cut", eq_preset: "none",
        filter_a: [[0, 0.5], [1, 0.5]], filter_b: [[0, 0.5], [1, 0.5]],
        fx_a: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] },
        fx_b: { type: "none", subdivision: 0.75, curve: [[0, 0], [1, 0]] }
    }
};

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

function buildMacroPatch(presetName) {
    var aliases = { "sonic": "club_overlap", "echo": "echo_out", "buildup": "drop_build", "brake": "slam" };
    var key = aliases[String(presetName || "").toLowerCase()] || String(presetName || "").toLowerCase();
    var m = MACRO_PRESETS[key] || MACRO_PRESETS["club_overlap"];
    var isBypass = Boolean(m.bypass) || key === "no_mix";
    var vpName = m.volume_preset || (m.vol_a ? "custom" : "smooth_crossfade");
    var vp = VOLUME_SUBPRESETS[vpName] || VOLUME_SUBPRESETS["smooth_crossfade"];
    var eqName = m.eq_preset || "none";
    var eq = EQ_SUBPRESETS[eqName] || EQ_SUBPRESETS["none"];

    var curves = {
        vol_a: deepClone(m.vol_a || vp.vol_a),
        vol_b: deepClone(m.vol_b || vp.vol_b),
        vol_interp: m.vol_a ? "linear" : (vp.interp || "smooth"),
        a_low: deepClone(eq.a_low), a_mid: deepClone(eq.a_mid), a_high: deepClone(eq.a_high),
        b_low: deepClone(eq.b_low), b_mid: deepClone(eq.b_mid), b_high: deepClone(eq.b_high),
        filter_a: deepClone(m.filter_a || [[0, 0.5], [1, 0.5]]),
        filter_b: deepClone(m.filter_b || [[0, 0.5], [1, 0.5]]),
        fx_a: deepClone((m.fx_a && m.fx_a.curve) || [[0, 0], [1, 0]]),
        fx_b: deepClone((m.fx_b && m.fx_b.curve) || [[0, 0], [1, 0]]),
        fx_a_2: deepClone((m.fx_a_2 && m.fx_a_2.curve) || [[0, 0], [1, 0]]),
        fx_b_2: deepClone((m.fx_b_2 && m.fx_b_2.curve) || [[0, 0], [1, 0]])
    };
    return {
        schema_version: 2,
        mode: isBypass ? "bypass" : (key === "no_transition" ? "none" : "custom"),
        bypass: isBypass,
        preset_name: key,
        presetName: key,
        bars: m.bars !== undefined ? m.bars : 8,
        beatmatch_mode: m.beatmatch || "ramp",
        beatmatch: (m.beatmatch || "ramp") !== "off",
        loop_a_beats: m.loop_a_beats || 0,
        loop_b_beats: m.loop_b_beats || 0,
        soft_entry_beats: 0.0,
        volume_preset: vpName,
        eq_preset: eqName,
        filter_preset: m.filter_preset || (
            (curves.filter_a.length === 2 && curves.filter_a[0][1] === 0.5 && curves.filter_a[1][1] === 0.5
             && curves.filter_b.length === 2 && curves.filter_b[0][1] === 0.5 && curves.filter_b[1][1] === 0.5)
            ? "none" : "custom"
        ),
        fx_a: { type: (m.fx_a && m.fx_a.type) || "none", subdivision: (m.fx_a && m.fx_a.subdivision) || 0.75 },
        fx_b: { type: (m.fx_b && m.fx_b.type) || "none", subdivision: (m.fx_b && m.fx_b.subdivision) || 0.75 },
        fx_a_2: { type: (m.fx_a_2 && m.fx_a_2.type) || "none", subdivision: (m.fx_a_2 && m.fx_a_2.subdivision) || 0.75 },
        fx_b_2: { type: (m.fx_b_2 && m.fx_b_2.type) || "none", subdivision: (m.fx_b_2 && m.fx_b_2.subdivision) || 0.75 },
        curves: curves
    };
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

// ── Phase 4 Smart Reorder (Cost Matrix + NN + Multi-Start + Directed 2-opt) ──

function smartReorder(tracks, analysisMap, opts) {
    var anchorVideoId = "";
    var multiStart = true;
    var existingTransitions = [];
    if (typeof opts === "object" && opts !== null) {
        anchorVideoId = String(opts.anchorVideoId || "");
        multiStart = opts.multiStart !== undefined ? Boolean(opts.multiStart) : true;
        existingTransitions = Array.isArray(opts.existingTransitions) ? opts.existingTransitions : [];
    }

    var list = Array.isArray(tracks) ? tracks : [];
    var n = list.length;
    if (n <= 2) {
        return {
            videoIds: list.map(function (t) { return String(t && t.videoId || ""); }),
            analyzedCount: 0,
            stats: {
                beforeCost: 0, afterCost: 0, costReductionPct: 0,
                avgBpmJump: 0, harmonicPairs: 0, totalPairs: Math.max(0, n - 1),
                preservedCustomCount: 0
            }
        };
    }

    var analyzedIndices = [];
    var unanalyzedIndices = [];
    var metas = new Array(n);
    var origIds = new Array(n);
    for (var i = 0; i < n; i++) {
        var vid = String(list[i] && list[i].videoId || "");
        origIds[i] = vid;
        var meta = (analysisMap && vid) ? analysisMap[vid] : null;
        metas[i] = meta || null;
        if (meta && Number(meta.bpm) > 0) analyzedIndices.push(i);
        else unanalyzedIndices.push(i);
    }

    if (analyzedIndices.length <= 2) {
        return {
            videoIds: origIds,
            analyzedCount: analyzedIndices.length,
            stats: {
                beforeCost: 0, afterCost: 0, costReductionPct: 0,
                avgBpmJump: 0, harmonicPairs: 0, totalPairs: Math.max(0, n - 1),
                preservedCustomCount: 0
            }
        };
    }

    var m = analyzedIndices.length;
    var costMat = new Array(m);
    for (var a = 0; a < m; a++) {
        costMat[a] = new Array(m);
        for (var b = 0; b < m; b++) {
            costMat[a][b] = a === b ? 0.0 : pairReorderCost(metas[analyzedIndices[a]], metas[analyzedIndices[b]]);
        }
    }

    function subPathCost(ord) {
        var c = 0.0;
        for (var k = 0; k < ord.length - 1; k++) c += costMat[ord[k]][ord[k + 1]];
        return c;
    }

    function nearestNeighbor(startSub) {
        var used = new Array(m);
        for (var k = 0; k < m; k++) used[k] = false;
        var path = [startSub];
        used[startSub] = true;
        var cur = startSub;
        for (var step = 1; step < m; step++) {
            var bestNext = -1;
            var bestCost = 1e18;
            for (var cand = 0; cand < m; cand++) {
                if (used[cand]) continue;
                var val = costMat[cur][cand];
                if (val < bestCost) { bestCost = val; bestNext = cand; }
            }
            path.push(bestNext);
            used[bestNext] = true;
            cur = bestNext;
        }
        return path;
    }

    function twoOpt(path, lockFirst) {
        var curPath = path.slice();
        var curCost = subPathCost(curPath);
        var startI = lockFirst ? 0 : -1;
        for (var pass = 0; pass < 50; pass++) {
            var improved = false;
            for (var ii = startI; ii < m - 2; ii++) {
                for (var jj = ii + 2; jj < m; jj++) {
                    var cand = curPath.slice();
                    var l = ii + 1;
                    var r = jj;
                    while (l < r) {
                        var tmp = cand[l]; cand[l] = cand[r]; cand[r] = tmp;
                        l++; r--;
                    }
                    var nc = subPathCost(cand);
                    if (nc < curCost - 1e-6) {
                        curPath = cand;
                        curCost = nc;
                        improved = true;
                    }
                }
            }
            if (!improved) break;
        }
        return curPath;
    }

    var anchorSub = 0;
    if (anchorVideoId) {
        for (var ai = 0; ai < m; ai++) {
            if (origIds[analyzedIndices[ai]] === anchorVideoId) { anchorSub = ai; break; }
        }
    }

    var bestSub = null;
    if (multiStart) {
        var stride = Math.max(1, Math.floor(m / 40));
        var starts = [];
        for (var s = 0; s < m; s += stride) starts.push(s);
        if (starts.indexOf(anchorSub) < 0) starts.unshift(anchorSub);
        var bestSubCost = 1e18;
        for (var si = 0; si < starts.length; si++) {
            var candPath = twoOpt(nearestNeighbor(starts[si]), false);
            var cc = subPathCost(candPath);
            if (cc < bestSubCost) { bestSubCost = cc; bestSub = candPath; }
        }
    } else {
        bestSub = twoOpt(nearestNeighbor(anchorSub), true);
    }

    var finalIndices = [];
    for (var fi = 0; fi < bestSub.length; fi++) finalIndices.push(analyzedIndices[bestSub[fi]]);
    for (var ui = 0; ui < unanalyzedIndices.length; ui++) finalIndices.push(unanalyzedIndices[ui]);

    var beforeCost = 0.0;
    for (var oi = 0; oi < n - 1; oi++) beforeCost += pairReorderCost(metas[oi], metas[oi + 1]);
    var afterCost = 0.0;
    var bpmJumpSum = 0.0;
    var bpmPairs = 0;
    var harmPairs = 0;
    for (var pi = 0; pi < finalIndices.length - 1; pi++) {
        var mA = metas[finalIndices[pi]];
        var mB = metas[finalIndices[pi + 1]];
        afterCost += pairReorderCost(mA, mB);
        if (mA && mB && Number(mA.bpm) > 0 && Number(mB.bpm) > 0) {
            var ba = Number(mA.bpm), bb = Number(mB.bpm);
            bpmJumpSum += Math.min(Math.abs(ba - bb), Math.abs(ba - 2.0 * bb), Math.abs(ba - 0.5 * bb));
            bpmPairs++;
            if (camelotDistance(mA.camelot, mB.camelot) <= 1) harmPairs++;
        }
    }

    var outIds = finalIndices.map(function (idx) { return origIds[idx]; });

    var customKeys = {};
    for (var ti = 0; ti < existingTransitions.length; ti++) {
        var tr = existingTransitions[ti];
        if (tr && (tr.mode === "custom" || tr.mode === "none" || isNoMix(tr))) {
            var fk = String(tr.from_track_id || tr.fromVideoId || "");
            var tk = String(tr.to_track_id || tr.toVideoId || "");
            if (fk && tk) customKeys[fk + "->" + tk] = true;
        }
    }
    var preservedCustom = 0;
    for (var ci = 0; ci < outIds.length - 1; ci++) {
        if (customKeys[outIds[ci] + "->" + outIds[ci + 1]]) preservedCustom++;
    }

    var redPct = beforeCost > 1e-6 ? Math.max(0, Math.round(((beforeCost - afterCost) / beforeCost) * 1000) / 10) : 0;
    return {
        videoIds: outIds,
        analyzedCount: m,
        stats: {
            beforeCost: Math.round(beforeCost * 100) / 100,
            afterCost: Math.round(afterCost * 100) / 100,
            costReductionPct: redPct,
            avgBpmJump: bpmPairs > 0 ? Math.round((bpmJumpSum / bpmPairs) * 10) / 10 : 0,
            harmonicPairs: harmPairs,
            totalPairs: bpmPairs,
            preservedCustomCount: preservedCustom
        }
    };
}

function autoRemixPlan(tracks, analysisMap, arcMode, existingTransitions) {
    var mode = String(arcMode || "club");
    var ordered = smartReorder(tracks, analysisMap, {
        multiStart: true,
        existingTransitions: existingTransitions || []
    });
    var ids = ordered.videoIds || [];

    var existingMap = {};
    var exList = Array.isArray(existingTransitions) ? existingTransitions : [];
    for (var ei = 0; ei < exList.length; ei++) {
        var et = exList[ei];
        if (et && (et.mode === "custom" || et.mode === "none" || isNoMix(et))) {
            var ef = String(et.from_track_id || et.fromVideoId || "");
            var eto = String(et.to_track_id || et.toVideoId || "");
            if (ef && eto) existingMap[ef + "->" + eto] = et;
        }
    }

    var transitions = [];
    var preservedCustom = 0;
    for (var i = 0; i < ids.length - 1; i++) {
        var fa = ids[i];
        var fb = ids[i + 1];
        var key = fa + "->" + fb;
        if (existingMap[key]) {
            transitions.push(existingMap[key]);
            preservedCustom++;
            continue;
        }
        var a = analysisMap ? analysisMap[fa] : null;
        var b = analysisMap ? analysisMap[fb] : null;
        if (!a || !b) continue;
        transitions.push(defaultTransitionObj(fa, fb, a, b));
    }

    var stats = Object.assign({}, ordered.stats, { preservedCustomCount: preservedCustom });
    return {
        videoIds: ids,
        transitions: transitions,
        analyzedCount: ordered.analyzedCount,
        stats: stats,
        arcMode: mode
    };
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
    for (var i = 0; i < PRESETS.length; i++) {
        if (PRESETS[i].id === name) return PRESETS[i].label;
    }
    return "Auto";
}

function formatBpm(bpm) {
    var n = Number(bpm || 0);
    if (!(n > 0)) return "";
    return Math.round(n) + " BPM";
}

function defaultTransitionObj(fromId, toId, analysisA, analysisB) {
    var bpmA = Number(analysisA && analysisA.bpm || 120);
    var durA = Number(analysisA && analysisA.duration || 180);
    var base = buildMacroPatch("club_overlap");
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
