.pragma library

var MAX_ITEMS = 500;
var MIN_RESUME_DUR = 120;
var MIN_WATCHED_SEC = 10;
var DONE_RATIO = 0.95;
var DONE_REMAINING_SEC = 90;

function _attachMaps(store) {
    var idx = Object.create(null);
    for (var i = 0; i < store.items.length; i++) {
        var p = store.items[i].path;
        if (p && idx[p] === undefined)
            idx[p] = i;
    }
    var fav = Object.create(null);
    for (var j = 0; j < store.favorites.length; j++) {
        if (store.favorites[j])
            fav[store.favorites[j]] = true;
    }
    Object.defineProperty(store, "_index", { value: idx, writable: true, enumerable: false, configurable: true });
    Object.defineProperty(store, "_favSet", { value: fav, writable: true, enumerable: false, configurable: true });
    return store;
}

function _ensureMaps(store) {
    if (!store._index || !store._favSet)
        _attachMaps(store);
}

function _rebuildIndex(store) {
    var idx = Object.create(null);
    for (var i = 0; i < store.items.length; i++) {
        var p = store.items[i].path;
        if (p && idx[p] === undefined)
            idx[p] = i;
    }
    Object.defineProperty(store, "_index", { value: idx, writable: true, enumerable: false, configurable: true });
}

function emptyStore() {
    return _attachMaps({
        items: [],
        favorites: [],
        prefs: {},
        missing: {}
    });
}

function normalizeStore(raw) {
    var s = {
        items: [],
        favorites: [],
        prefs: {},
        missing: {}
    };
    if (!raw || typeof raw !== "object")
        return _attachMaps(s);
    if (Array.isArray(raw.items)) {
        var seen = Object.create(null);
        for (var i = 0; i < raw.items.length && s.items.length < MAX_ITEMS; i++) {
            var it = raw.items[i];
            if (!it || typeof it.path !== "string" || !it.path || seen[it.path])
                continue;
            seen[it.path] = true;
            s.items.push({
                path: it.path,
                title: String(it.title || ""),
                pos: Math.max(0, Number(it.pos) || 0),
                dur: Math.max(0, Number(it.dur) || 0),
                at: Number(it.at) || 0,
                done: Boolean(it.done)
            });
        }
    }
    if (Array.isArray(raw.favorites)) {
        var fseen = Object.create(null);
        for (var j = 0; j < raw.favorites.length; j++) {
            var fp = String(raw.favorites[j] || "");
            if (fp && !fseen[fp]) {
                fseen[fp] = true;
                s.favorites.push(fp);
            }
        }
    }
    if (raw.prefs && typeof raw.prefs === "object" && !Array.isArray(raw.prefs))
        s.prefs = raw.prefs;
    if (raw.missing && typeof raw.missing === "object" && !Array.isArray(raw.missing))
        s.missing = raw.missing;
    return _attachMaps(s);
}

// Rules:
// - duration < 120s: ignore position (pos=0), still record history entry
// - pos < 10s watched: pos=0, done=false
// - pos >= 95% of dur OR remaining <= 90s: pos=0, done=true
function computeProgress(pos, dur) {
    var d = Math.max(0, Number(dur) || 0);
    var p = Math.max(0, Number(pos) || 0);
    if (d > 0 && p > d)
        p = d;
    if (d < MIN_RESUME_DUR)
        return { pos: 0, dur: d, done: false };
    if (p < MIN_WATCHED_SEC)
        return { pos: 0, dur: d, done: false };
    if (p / d >= DONE_RATIO || (d - p) <= DONE_REMAINING_SEC)
        return { pos: 0, dur: d, done: true };
    return { pos: Math.round(p * 10) / 10, dur: d, done: false };
}

function recordProgress(store, path, pos, dur, title, nowMs) {
    if (!path)
        return store;
    _ensureMaps(store);
    var prog = computeProgress(pos, dur);
    var t = nowMs !== undefined ? Number(nowMs) : Date.now();
    var items = store.items;
    var existingIdx = store._index[path];
    var idx = (existingIdx !== undefined && items[existingIdx] && items[existingIdx].path === path) ? existingIdx : -1;
    var prevTitle = idx >= 0 ? items[idx].title : "";
    var entry = {
        path: path,
        title: String(title || prevTitle || ""),
        pos: prog.pos,
        dur: prog.dur > 0 ? prog.dur : (idx >= 0 ? items[idx].dur : 0),
        at: t,
        done: prog.done
    };
    if (idx >= 0)
        items.splice(idx, 1);
    items.unshift(entry);
    if (items.length > MAX_ITEMS)
        items.length = MAX_ITEMS;
    _rebuildIndex(store);
    if (store.missing && store.missing[path])
        delete store.missing[path];
    return store;
}

function _entryFor(store, path) {
    if (!store || !path)
        return null;
    _ensureMaps(store);
    var idx = store._index[path];
    if (idx === undefined)
        return null;
    var it = store.items[idx];
    return (it && it.path === path) ? it : null;
}

function resumePosition(store, path) {
    var it = _entryFor(store, path);
    if (!it || it.done || it.dur < MIN_RESUME_DUR || it.pos < MIN_WATCHED_SEC)
        return 0;
    return it.pos;
}

function isWatched(store, path) {
    var it = _entryFor(store, path);
    return !!(it && it.done);
}

function setWatched(store, path, watched, title, nowMs) {
    if (!store || !path)
        return store;
    _ensureMaps(store);
    var want = Boolean(watched);
    var t = nowMs !== undefined ? Number(nowMs) : Date.now();
    var items = store.items;
    var existingIdx = store._index[path];
    var idx = (existingIdx !== undefined && items[existingIdx] && items[existingIdx].path === path) ? existingIdx : -1;
    if (idx >= 0) {
        var cur = items[idx];
        cur.done = want;
        cur.pos = 0;
        cur.at = t;
        if (title)
            cur.title = String(title);
        if (idx > 0) {
            items.splice(idx, 1);
            items.unshift(cur);
            _rebuildIndex(store);
        }
        return store;
    }
    if (!want)
        return store;
    items.unshift({
        path: path,
        title: String(title || ""),
        pos: 0,
        dur: 0,
        at: t,
        done: true
    });
    if (items.length > MAX_ITEMS)
        items.length = MAX_ITEMS;
    _rebuildIndex(store);
    return store;
}

function progress(store, path) {
    var it = _entryFor(store, path);
    if (!it)
        return 0;
    if (it.done)
        return 1;
    if (it.dur < MIN_RESUME_DUR || it.pos < MIN_WATCHED_SEC)
        return 0;
    var r = it.pos / it.dur;
    return r < 0 ? 0 : (r > 1 ? 1 : r);
}

function continueWatching(store, limit) {
    if (!store)
        return [];
    var n = limit > 0 ? limit : 12;
    var out = [];
    for (var i = 0; i < store.items.length && out.length < n; i++) {
        var it = store.items[i];
        if (!it.done && it.pos >= MIN_WATCHED_SEC && it.dur >= MIN_RESUME_DUR && !(store.missing && store.missing[it.path]))
            out.push(it);
    }
    return out;
}

function recent(store, limit) {
    if (!store)
        return [];
    var n = limit > 0 ? limit : 20;
    var out = [];
    for (var i = 0; i < store.items.length && out.length < n; i++) {
        var it = store.items[i];
        if (!(store.missing && store.missing[it.path]))
            out.push(it);
    }
    return out;
}

function forget(store, path) {
    if (!store || !path)
        return false;
    _ensureMaps(store);
    var changed = false;
    for (var i = store.items.length - 1; i >= 0; i--) {
        if (store.items[i].path === path) {
            store.items.splice(i, 1);
            changed = true;
        }
    }
    if (changed)
        _rebuildIndex(store);
    if (store.prefs && Object.prototype.hasOwnProperty.call(store.prefs, path)) {
        delete store.prefs[path];
        changed = true;
    }
    if (store.missing && Object.prototype.hasOwnProperty.call(store.missing, path)) {
        delete store.missing[path];
        changed = true;
    }
    return changed;
}

function clearStore(store) {
    if (!store)
        return;
    store.items = [];
    store.missing = {};
    _rebuildIndex(store);
}

function toggleFavorite(store, path) {
    if (!store || !path)
        return false;
    _ensureMaps(store);
    if (store._favSet[path]) {
        delete store._favSet[path];
        var idx = store.favorites.indexOf(path);
        if (idx >= 0)
            store.favorites.splice(idx, 1);
        return false;
    }
    store._favSet[path] = true;
    store.favorites.push(path);
    return true;
}

function isFavorite(store, path) {
    if (!store || !path)
        return false;
    _ensureMaps(store);
    return !!store._favSet[path];
}
