.pragma library

// Filter and order of a loaded track list. `plays` maps a track to its play count.
function fold(text) {
    return String(text || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
}
function artistOf(t) {
    var a = (t.artists && t.artists.length ? t.artists[0] : t.artist) || "";
    return typeof a === "string" ? a : a.name || "";
}
function albumOf(t) {
    return typeof t.album === "string" ? t.album : (t.album && t.album.name) || "";
}
function matches(t, words) {
    var names = Array.from(t.artists || []).map(function (a) { return typeof a === "string" ? a : a && a.name || ""; });
    var hay = fold([t.title, names.join(" "), t.artist, albumOf(t)].join(" "));
    return words.every(function (w) { return hay.indexOf(w) >= 0; });
}
function apply(list, sort, filter, plays) {
    var words = fold(filter).split(/\s+/).filter(Boolean);
    var out = words.length ? list.filter(function (t) { return matches(t, words); }) : Array.from(list);
    var key = sort === "title" ? function (t) { return fold(t.title); }
        : sort === "artist" ? function (t) { return fold(artistOf(t)) + "\u0000" + fold(albumOf(t)); }
        : sort === "album" ? function (t) { return fold(albumOf(t)) || "\uffff"; } : null;
    var rows = out.map(function (t, i) { return { t: t, i: i, k: key ? key(t) : sort === "plays" ? plays(t) : 0 }; });
    if (key) rows.sort(function (a, b) { return a.k < b.k ? -1 : a.k > b.k ? 1 : a.i - b.i; });
    else if (sort === "plays") rows.sort(function (a, b) { return b.k - a.k || a.i - b.i; });
    else return out;
    return rows.map(function (r) { return r.t; });
}
