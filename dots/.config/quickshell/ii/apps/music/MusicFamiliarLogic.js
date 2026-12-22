.pragma library

// Pure functions behind MusicFamiliar: shelves made only of what the user already knows (liked
// songs, the library, history and real play counts). The same seed always deals the same shelves.
// A shelf is { id, name, names[], items[] }; the titles are written by MusicFamiliar.
var LIMIT = 20;
var MIN = 6;
var ARTIST_MIN = 5;

function rng(seed) {
    var a = seed >>> 0;
    return function () {
        a = (a + 0x6D2B79F5) >>> 0;
        var t = Math.imul(a ^ (a >>> 15), 1 | a);
        t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
        return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
}

function shuffle(list, rnd) {
    var out = list.slice();
    for (var i = out.length - 1; i > 0; i--) {
        var j = Math.floor(rnd() * (i + 1));
        var x = out[i];
        out[i] = out[j];
        out[j] = x;
    }
    return out;
}

function names(item) {
    return Array.from(item.artists || []).map(function (a) {
        return String(typeof a === "string" ? a : (a && a.name) || "").trim();
    }).filter(Boolean);
}

// What is worth keeping of a song between runs.
function slim(item) {
    var out = { type: "song", videoId: item.videoId, title: item.title || "", artists: names(item),
        thumbnail: item.thumbnail || item.coverUrl || "" };
    if (item.artistIds && item.artistIds.length) out.artistIds = Array.from(item.artistIds);
    if (item.album) out.album = item.album;
    if (item.albumId) out.albumId = item.albumId;
    if (item.duration) out.duration = item.duration;
    return out;
}

// Every known song once: r = place in the history, k = in the likes, b = in the library (all
// newest first, -1 = not there), n = plays counted here, l = last of them.
function index(source) {
    var map = {};
    var songs = [];
    function read(list, field) {
        Array.from(list || []).forEach(function (item, i) {
            if (!item || !/^[\w-]{11}$/.test(item.videoId || "") || !item.title || item.type === "episode") return;
            var s = map[item.videoId];
            if (!s) {
                var who = names(item);
                if (!who.length) return;
                s = map[item.videoId] = { item: slim(item), artist: who[0].toLowerCase(), name: who[0], r: -1, k: -1, b: -1, n: 0, l: 0 };
                songs.push(s);
            }
            if (field === "n") {
                s.n = item.playCount || 0;
                s.l = item.lastPlayed || 0;
            } else if (s[field] < 0) s[field] = i;
        });
    }
    read(source.liked, "k");
    read(source.library, "b");
    read(source.history, "r");
    read(source.counted, "n");
    return songs;
}

// Artists by how much of them the user keeps and plays.
function artists(songs) {
    var map = {};
    songs.forEach(function (s) {
        var a = map[s.artist] || (map[s.artist] = { key: s.artist, name: s.name, songs: [], weight: 0 });
        a.songs.push(s);
        a.weight += (s.k >= 0 ? 2 : 0) + (s.b >= 0 ? 1 : 0) + (s.r >= 0 ? 3 : 0) + Math.min(10, s.n);
    });
    return Object.keys(map).map(function (k) { return map[k]; })
        .sort(function (a, b) { return b.weight - a.weight || (a.key < b.key ? -1 : 1); });
}

// Up to `limit` songs, at most `each` per artist and one per album (the same cover twice in a row
// of covers looks like a mistake).
function take(list, limit, each) {
    var count = {};
    var out = [];
    for (var i = 0; i < list.length && out.length < limit; i++) {
        var key = list[i].artist;
        var album = list[i].item.albumId || "";
        if ((count[key] || 0) >= each || (album && count[album])) continue;
        if (album) count[album] = 1;
        count[key] = (count[key] || 0) + 1;
        out.push(list[i]);
    }
    return out;
}

function albums(songs) {
    var map = {};
    songs.forEach(function (s) {
        var id = s.item.albumId;
        if (!id || !s.item.album) return;
        var a = map[id] || (map[id] = { n: 0, item: { type: "album", browseId: id, title: s.item.album, artists: s.item.artists,
            artistIds: s.item.artistIds || [], thumbnail: s.item.thumbnail } });
        a.n++;
    });
    return Object.keys(map).map(function (k) { return map[k]; })
        .sort(function (a, b) { return b.n - a.n || (a.item.browseId < b.item.browseId ? -1 : 1); });
}

// `seen` (id → true) holds what is on the page already; what a shelf takes is added to it.
function shelf(id, picked, seen, min, name, who) {
    if (picked.length < (min || MIN)) return null;
    picked.forEach(function (s) { seen[s.item.videoId || s.item.browseId || s.item.playlistId] = true; });
    return { id: id, name: name || "", names: who || [], items: picked.map(function (s) { return s.item; }) };
}

// `forgotten`: what the service itself picked as such, a handful, ahead of ours.
function opening(songs, seed, seen, now, forgotten) {
    var rnd = rng(seed);
    var free = function (s) { return !seen[s.item.videoId || s.item.browseId]; };
    var out = [];
    var add = function (s) { if (s) out.push(s); };
    var ranked = artists(songs);

    // Liked long ago and absent from the history. Few likes: the older half of them.
    var liked = songs.filter(function (s) { return s.k >= 0; }).length;
    var from = Math.min(120, Math.floor(liked / 2));
    var theirs = (forgotten || []).map(function (i) { return { item: i }; })
        .filter(function (s) { return (s.item.videoId || s.item.browseId || s.item.playlistId) && free(s); });
    theirs.forEach(function (s) { seen[s.item.videoId || s.item.browseId || s.item.playlistId] = true; });
    add(shelf("while", theirs.concat(take(shuffle(songs.filter(function (s) {
        return free(s) && s.r < 0 && (s.k >= from || s.n >= 3) && !(s.l && now - s.l < 60 * 86400000);
    }), rnd), Math.max(0, LIMIT - theirs.length), 1)), seen));

    add(shelf("repeat", songs.filter(function (s) { return s.n >= 2 && free(s); })
        .sort(function (a, b) { return b.n - a.n || b.l - a.l; }).slice(0, LIMIT), seen));

    // Two or three songs of each artist that matters most.
    var top = {};
    ranked.filter(function (a) { return a.songs.length > 1; }).slice(0, 14).forEach(function (a) { top[a.key] = true; });
    add(shelf("favorites", take(shuffle(songs.filter(function (s) { return top[s.artist] && free(s); }), rnd), LIMIT, 2), seen));

    add(shelf("albums", take(shuffle(albums(songs).filter(free).slice(0, 40)
        .map(function (a) { return { item: a.item, artist: String(a.item.artists[0]).toLowerCase() }; }), rnd), LIMIT, 2), seen));

    add(shelf("library", take(shuffle(songs.filter(function (s) { return s.b >= 0 && s.k < 0 && free(s); }), rnd), LIMIT, 2), seen));

    add(shelf("variety", take(shuffle(songs.filter(free), rnd), LIMIT, 1), seen));
    return out;
}

// The endless page: one more shelf each `turn`, null when every known song was shown.
function next(songs, seed, turn, seen) {
    var rnd = rng(seed + 7919 * (turn + 1));
    var free = function (s) { return !seen[s.item.videoId || s.item.browseId]; };
    var left = songs.filter(free);
    var makers = {
        artist: function () {
            var able = artists(left).filter(function (a) { return a.songs.length >= ARTIST_MIN; });
            if (!able.length) return null;
            var a = able[Math.floor(rnd() * Math.min(3, able.length))];
            return shelf("artist", shuffle(a.songs, rnd).slice(0, LIMIT), seen, ARTIST_MIN, a.name);
        },
        mix: function () {
            var picked = take(shuffle(left, rnd), LIMIT, 2);
            return shelf("mix", picked, seen, MIN, "", artists(picked).slice(0, 3).map(function (a) { return a.name; }));
        },
        old: function () {
            var list = left.filter(function (s) { return s.k >= 0 && s.r < 0; }).sort(function (a, b) { return b.k - a.k; });
            return shelf("old", take(shuffle(list.slice(0, Math.max(60, list.length / 3)), rnd), LIMIT, 2), seen);
        },
        albums: function () {
            var list = albums(songs).filter(free).slice(0, 40).map(function (a) {
                return { item: a.item, artist: String(a.item.artists[0]).toLowerCase() };
            });
            return shelf("albums", take(shuffle(list, rnd), LIMIT, 2), seen);
        }
    };
    var order = ["artist", "mix", "old", "artist", "albums", "mix"];
    for (var i = 0; i < order.length; i++) {
        var made = makers[order[(turn + i) % order.length]]();
        if (made) return made;
    }
    return null;
}
