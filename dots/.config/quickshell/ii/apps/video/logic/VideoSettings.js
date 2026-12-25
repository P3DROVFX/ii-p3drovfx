.pragma library

var DEFAULTS = {
    volume: 100,
    muted: false,
    rememberVolume: true,
    speed: 1,
    rememberSpeed: false,
    seekShort: 5,
    seekLong: 30,
    seekButton: 10,
    resume: "always",
    atEnd: "next",
    loopQueue: false,
    shuffle: false,
    openFullscreen: false,
    siblings: true,
    hwdec: "auto",
    gpu: "auto",
    quality: "balanced",
    fillMode: "fit",
    backend: "auto",
    audioLang: "",
    subLang: "",
    normalize: false,
    boost: false,
    audioDevice: "auto",
    subAuto: true,
    subScale: 1,
    subFont: "",
    subColor: "",
    subOutline: 3,
    subBackground: "",
    subPosition: 100,
    subKeepAss: true,
    hideControls: true,
    hideDelay: 2500,
    progressStyle: "wavy",
    seekPreview: true,
    clickPauses: true,
    wheelVolume: true,
    showRemaining: true,
    privateMode: false,
    mpris: true,
    inhibitIdle: true,
    folders: [],
    sort: "recent",
    grid: true,
    railOpen: false,
    thumbCacheMB: 200,
    pipWidth: 0 // 0 = chosen by window_mode.sh
};

var ENUMS = {
    resume: ["always", "ask", "never"],
    atEnd: ["stop", "next", "close"],
    backend: ["auto", "qt"],
    gpu: ["auto", "system"],
    fillMode: ["fit", "fill", "stretch", "original"],
    quality: ["fast", "balanced", "high"],
    progressStyle: ["wavy", "flat"],
    sort: ["recent", "name", "duration", "size", "folder"]
};

function hasKey(key) {
    return Object.prototype.hasOwnProperty.call(DEFAULTS, key);
}

function getDefault(key) {
    if (!hasKey(key))
        return undefined;
    var v = DEFAULTS[key];
    return Array.isArray(v) ? v.slice() : v;
}

function _equal(a, b) {
    if (a === b)
        return true;
    if (Array.isArray(a) && Array.isArray(b)) {
        if (a.length !== b.length)
            return false;
        for (var i = 0; i < a.length; i++) {
            if (a[i] !== b[i])
                return false;
        }
        return true;
    }
    return false;
}

function normalizeValue(key, value) {
    if (!hasKey(key))
        return undefined;
    var def = DEFAULTS[key];
    if (Array.isArray(def))
        return Array.isArray(value) ? value.map(function (x) { return String(x); }).filter(Boolean) : [];
    if (typeof def === "boolean")
        return Boolean(value);
    if (typeof def === "number") {
        var n = Number(value);
        if (!isFinite(n))
            return def;
        if (key === "volume")
            return Math.max(0, Math.min(150, Math.round(n)));
        if (key === "speed")
            return Math.max(0.1, Math.min(4, Math.round(n * 100) / 100));
        if (key === "seekShort" || key === "seekLong" || key === "seekButton")
            return Math.max(1, Math.min(300, Math.round(n)));
        if (key === "subScale")
            return Math.max(0.25, Math.min(4, Math.round(n * 100) / 100));
        if (key === "subOutline")
            return Math.max(0, Math.min(10, Math.round(n * 10) / 10));
        if (key === "subPosition")
            return Math.max(0, Math.min(100, Math.round(n)));
        if (key === "hideDelay")
            return Math.max(500, Math.min(15000, Math.round(n)));
        if (key === "pipWidth")
            return n <= 0 ? 0 : Math.max(240, Math.round(n));
        if (key === "thumbCacheMB")
            return Math.max(20, Math.min(5000, Math.round(n)));
        return n;
    }
    var s = String(value === null || value === undefined ? def : value);
    if (Object.prototype.hasOwnProperty.call(ENUMS, key)) {
        if (ENUMS[key].indexOf(s) < 0)
            return def;
    }
    return s;
}

function getOpt(overrides, key) {
    if (!hasKey(key))
        return undefined;
    if (overrides && Object.prototype.hasOwnProperty.call(overrides, key))
        return normalizeValue(key, overrides[key]);
    return getDefault(key);
}

// Returns a sparse object containing only known keys that differ from DEFAULTS.
function diffFromDefaults(raw) {
    var out = {};
    if (!raw || typeof raw !== "object")
        return out;
    var keys = Object.keys(DEFAULTS);
    for (var i = 0; i < keys.length; i++) {
        var k = keys[i];
        if (!Object.prototype.hasOwnProperty.call(raw, k))
            continue;
        var norm = normalizeValue(k, raw[k]);
        if (!_equal(norm, DEFAULTS[k]))
            out[k] = norm;
    }
    return out;
}

function setOpt(overrides, key, value) {
    var next = {};
    if (overrides && typeof overrides === "object") {
        var existing = Object.keys(overrides);
        for (var i = 0; i < existing.length; i++) {
            var ek = existing[i];
            if (hasKey(ek))
                next[ek] = Array.isArray(overrides[ek]) ? overrides[ek].slice() : overrides[ek];
        }
    }
    if (!hasKey(key))
        return next;
    var norm = normalizeValue(key, value);
    if (_equal(norm, DEFAULTS[key]))
        delete next[key];
    else
        next[key] = norm;
    return next;
}
