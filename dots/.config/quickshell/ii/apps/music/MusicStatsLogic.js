.pragma library

// Pure functions behind MusicStats: a compact listening log kept only on this computer.
// tracks[id] = { t, a[], ai[], al, ali, c, d, n, s, f, l, m: { "YYYY-MM": plays } }
// months["YYYY-MM"] = { s: seconds, n: plays }; episodes[id] = { p, d, at }
var VERSION = 1;
var MAX_TRACKS = 3000;
var MAX_EPISODES = 300;
var EPISODE_MIN_MS = 15000;
var EPISODE_END_MS = 60000;

function empty() {
    return { version: VERSION, tracks: {}, months: {}, episodes: {} };
}

function parse(text) {
    var raw = null;
    try { raw = JSON.parse(text || ""); } catch (e) { return empty(); }
    if (!raw || typeof raw !== "object" || raw.version !== VERSION) return empty();
    var out = empty();
    ["tracks", "months", "episodes"].forEach(function (k) {
        if (raw[k] && typeof raw[k] === "object" && !(raw[k] instanceof Array)) out[k] = raw[k];
    });
    return out;
}

function monthKey(ms) {
    var d = new Date(ms);
    return d.getFullYear() + "-" + ("0" + (d.getMonth() + 1)).slice(-2);
}

// A listen counts after half the track or four minutes, whichever is first (never under 20 s).
function countsAfter(durationSec) {
    var d = Number(durationSec) || 0;
    return d > 0 ? Math.max(Math.min(20, d * 0.9), Math.min(240, d / 2)) : 30;
}

// "online", "local" or the server's id, from the track id alone.
function sourceOf(id) {
    var s = String(id || "");
    return s.indexOf("local:") === 0 ? "local" : s.indexOf("jf-") === 0 ? s.split(":")[0] : "online";
}

// Adds to a month's totals, overall and for the track's source.
function addMonth(data, id, field, amount, now) {
    var key = monthKey(now);
    var row = data.months[key] || (data.months[key] = { s: 0, n: 0, by: {} });
    row[field] += amount;
    row.by = row.by || {};
    var src = sourceOf(id);
    var part = row.by[src] || (row.by[src] = { s: 0, n: 0 });
    part[field] += amount;
}

function addSeconds(data, id, seconds, now) {
    if (!(seconds > 0)) return;
    addMonth(data, id, "s", seconds, now);
    if (data.tracks[id]) data.tracks[id].s = (data.tracks[id].s || 0) + seconds;
}

// `track`: { id, title, artists[], artistIds[], album, albumId, cover, duration (s) }
function addPlay(data, track, now) {
    if (!track || !track.id) return;
    var key = monthKey(now);
    var row = data.tracks[track.id] || { n: 0, s: 0, f: now, m: {} };
    row.t = track.title || row.t || "";
    row.a = track.artists || row.a || [];
    row.ai = track.artistIds || row.ai || [];
    row.al = track.album || row.al || "";
    row.ali = track.albumId || row.ali || "";
    row.c = track.cover || row.c || "";
    row.d = Number(track.duration) || row.d || 0;
    row.n = (row.n || 0) + 1;
    row.l = now;
    row.m = row.m || {};
    row.m[key] = (row.m[key] || 0) + 1;
    data.tracks[track.id] = row;
    addMonth(data, track.id, "n", 1, now);
    prune(data);
}

// Drops the least played, oldest entries once over the cap (a tenth at a time).
function prune(data) {
    var ids = Object.keys(data.tracks);
    if (ids.length <= MAX_TRACKS) return;
    ids.sort(function (a, b) {
        var x = data.tracks[a], y = data.tracks[b];
        return (x.n || 0) - (y.n || 0) || (x.l || 0) - (y.l || 0);
    });
    ids.slice(0, ids.length - Math.floor(MAX_TRACKS * 0.9)).forEach(function (id) { delete data.tracks[id]; });
}

// Plays inside a period: "all", a year ("2026") or a month ("2026-12").
function playsIn(row, period) {
    if (!period || period === "all") return row.n || 0;
    var sum = 0;
    for (var k in (row.m || {}))
        if (k === period || k.indexOf(period + "-") === 0) sum += row.m[k];
    return sum;
}

function toItem(id, row, plays) {
    return {
        type: "song", videoId: id, title: row.t || "", artists: row.a || [], artistIds: row.ai || [],
        artistsText: (row.a || []).join(", "), album: row.al || "", albumId: row.ali || "",
        thumbnail: row.c || "", coverUrl: row.c || "", duration: row.d || 0, durationSeconds: row.d || 0, durationMs: (row.d || 0) * 1000,
        playCount: plays, lastPlayed: row.l || 0
    };
}

function topTracks(data, period, limit, accept) {
    var out = [];
    for (var id in data.tracks) {
        if (accept && !accept(id)) continue;
        var n = playsIn(data.tracks[id], period);
        if (n > 0) out.push({ id: id, n: n, l: data.tracks[id].l || 0 });
    }
    out.sort(function (a, b) { return b.n - a.n || b.l - a.l; });
    return out.slice(0, limit || 50).map(function (r) { return toItem(r.id, data.tracks[r.id], r.n); });
}

function topArtists(data, period, limit, accept) {
    var map = {};
    for (var id in data.tracks) {
        if (accept && !accept(id)) continue;
        var row = data.tracks[id];
        var n = playsIn(row, period);
        if (n <= 0) continue;
        (row.a || []).forEach(function (name, i) {
            var key = String(name || "").trim().toLowerCase();
            if (!key) return;
            var a = map[key] || (map[key] = { type: "artist", key: key, title: name, browseId: "", thumbnail: "", plays: 0, best: 0, l: 0 });
            a.plays += n;
            a.l = Math.max(a.l, row.l || 0);
            if (!a.browseId && row.ai && row.ai[i]) a.browseId = row.ai[i];
            if (n > a.best && row.c) { a.best = n; a.thumbnail = row.c; }
        });
    }
    return Object.keys(map).map(function (k) { return map[k]; })
        .sort(function (a, b) { return b.plays - a.plays || b.l - a.l; }).slice(0, limit || 20);
}

function totals(data, period, source) {
    var out = { seconds: 0, plays: 0, tracks: 0, artists: 0 };
    for (var k in data.months)
        if (!period || period === "all" || k === period || k.indexOf(period + "-") === 0) {
            // Months counted before the split by source only have the overall numbers.
            var row = source && data.months[k].by ? data.months[k].by[source] || {} : data.months[k];
            out.seconds += row.s || 0;
            out.plays += row.n || 0;
        }
    var names = {};
    for (var id in data.tracks) {
        if ((source && sourceOf(id) !== source) || playsIn(data.tracks[id], period) <= 0) continue;
        out.tracks++;
        (data.tracks[id].a || []).forEach(function (n) { names[String(n).toLowerCase()] = true; });
    }
    out.artists = Object.keys(names).length;
    return out;
}

// Remembers where an episode stopped; the first seconds and the credits clear the mark.
function setEpisode(data, id, posMs, durMs, now) {
    if (!id) return false;
    var had = !!data.episodes[id];
    if (posMs < EPISODE_MIN_MS || (durMs > 0 && posMs > durMs - EPISODE_END_MS)) {
        delete data.episodes[id];
        return had;
    }
    data.episodes[id] = { p: Math.round(posMs), d: Math.round(durMs) || 0, at: now };
    var ids = Object.keys(data.episodes);
    if (ids.length > MAX_EPISODES) {
        ids.sort(function (a, b) { return data.episodes[a].at - data.episodes[b].at; });
        ids.slice(0, ids.length - MAX_EPISODES).forEach(function (x) { delete data.episodes[x]; });
    }
    return true;
}

var DAY = 86400000;
function pick(data, limit, accept, wanted, order) {
    var out = [];
    for (var id in data.tracks)
        if ((!accept || accept(id)) && wanted(data.tracks[id])) out.push({ id: id, r: data.tracks[id] });
    out.sort(function (a, b) { return order(a.r, b.r); });
    return out.slice(0, limit || 50).map(function (x) { return toItem(x.id, x.r, x.r.n || 0); });
}
// First heard in the last 30 days and played again since.
function newFinds(data, limit, accept, now) {
    return pick(data, limit, accept, function (r) { return r.n >= 2 && now - (r.f || 0) < 30 * DAY; },
        function (a, b) { return b.n - a.n || b.l - a.l; });
}
// Played three times or more, but not in the last two months.
function forgotten(data, limit, accept, now) {
    return pick(data, limit, accept, function (r) { return r.n >= 3 && now - (r.l || 0) > 60 * DAY; },
        function (a, b) { return b.n - a.n || a.l - b.l; });
}
