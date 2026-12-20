.pragma library
.import qs.services 1.0 as Services

function tr(text) {
    return Services.Translation.tr(text);
}

function normalizePath(p) {
    let s = String(p || "").trim();
    if (s.length > 1) s = s.replace(/\/+$/, "");
    return s;
}

function basename(p) {
    const clean = normalizePath(p);
    if (!clean) return "";
    if (clean === "/") return "/";
    const idx = clean.lastIndexOf("/");
    return idx >= 0 ? clean.slice(idx + 1) : clean;
}

function albumKey(artist, album) {
    return String(artist || "").trim().toLowerCase() + "\u0000" + String(album || "").trim().toLowerCase();
}

function albumIdFor(sourceId, artist, album) {
    const src = String(sourceId || "local");
    const a = String(artist || "").trim();
    const b = String(album || "").trim();
    if (!b) return "";
    return a
        ? src + ":album:" + encodeURIComponent(a) + ":" + encodeURIComponent(b)
        : src + ":album:" + encodeURIComponent(b);
}

// Reuses MusicSources.normalizeTrack when `normalizer` is supplied, adding only the
// navigation IDs/fields needed by home and library cards.
function normalizeTracks(rawTracks, sourceId, normalizer) {
    const out = [];
    const src = String(sourceId || "local");
    const hasNorm = typeof normalizer === "function";
    for (const raw of (rawTracks || [])) {
        if (!raw || typeof raw !== "object") continue;
        const base = hasNorm ? normalizer(raw, src) : raw;
        if (!base) continue;
        const videoId = String(base.videoId || base.id || "").trim();
        if (!videoId) continue;
        const artist = String(base.artist || "").trim();
        const album = String(base.album || "").trim();
        const dur = Number(base.durationSeconds ?? base.duration ?? 0) || 0;
        const item = Object.assign({}, base, {
            videoId: videoId,
            id: videoId,
            title: String(base.title || base.filename || tr("Untitled")),
            artist: artist,
            artists: Array.isArray(base.artists) && base.artists.length > 0 ? base.artists : (artist ? [artist] : []),
            artistIds: Array.isArray(base.artistIds) && base.artistIds.length > 0 ? base.artistIds : (artist ? [src + ":artist:" + encodeURIComponent(artist)] : []),
            album: album,
            albumId: base.albumId || albumIdFor(src, artist, album),
            duration: dur,
            durationSeconds: dur,
            durationMs: Number(base.durationMs || dur * 1000) || 0,
            folder: normalizePath(base.folder || ""),
            available: base.available !== false,
            type: "song"
        });
        out.push(item);
    }
    return out;
}

function addedMillis(v) {
    if (!v) return 0;
    if (typeof v === "number") return v < 1e11 ? v * 1000 : v;
    const parsed = Date.parse(String(v));
    return isNaN(parsed) ? 0 : parsed;
}

// Groups albums by (artist, album) using a null-prototype map so untrusted metadata
// keys (__proto__, constructor, toString) and identical titles across artists never collide.
function albumsFromTracks(tracks, sourceId) {
    const map = Object.create(null);
    const src = String(sourceId || "local");
    for (const t of (tracks || [])) {
        const name = String(t?.album || "").trim();
        if (!name) continue;
        const artist = String(t?.artist || "").trim();
        const key = albumKey(artist, name);
        if (!map[key]) {
            const id = t.albumId || albumIdFor(src, artist, name);
            map[key] = {
                type: "album",
                browseId: id,
                id: id,
                title: name,
                artist: artist,
                artists: artist ? [artist] : [],
                artistIds: artist ? [src + ":artist:" + encodeURIComponent(artist)] : [],
                thumbnail: String(t.thumbnail || ""),
                added: addedMillis(t.added),
                tracks: []
            };
        }
        const entry = map[key];
        entry.tracks.push(t);
        if (!entry.thumbnail && t.thumbnail) entry.thumbnail = String(t.thumbnail);
        const ts = addedMillis(t.added);
        if (ts > entry.added) entry.added = ts;
    }
    const list = Object.keys(map).map(k => {
        const a = map[k];
        a.trackCount = a.tracks.length;
        a.subtitle = (a.artist ? a.artist + " · " : "") + (a.trackCount === 1 ? tr("1 track") : tr("%1 tracks").replace("%1", String(a.trackCount)));
        return a;
    });
    list.sort((a, b) => (b.added - a.added) || a.title.localeCompare(b.title) || a.artist.localeCompare(b.artist));
    return list;
}

function artistsFromTracks(tracks, sourceId) {
    const map = Object.create(null);
    const src = String(sourceId || "local");
    for (const t of (tracks || [])) {
        const name = String(t?.artist || "").trim();
        if (!name) continue;
        const key = name.toLowerCase();
        if (!map[key]) {
            const id = src + ":artist:" + encodeURIComponent(name);
            map[key] = {
                type: "artist",
                browseId: id,
                id: id,
                title: name,
                thumbnail: String(t.thumbnail || ""),
                tracks: []
            };
        }
        const entry = map[key];
        entry.tracks.push(t);
        if (!entry.thumbnail && t.thumbnail) entry.thumbnail = String(t.thumbnail);
    }
    const list = Object.keys(map).map(k => {
        const a = map[k];
        a.trackCount = a.tracks.length;
        a.subtitle = a.trackCount === 1 ? tr("1 song") : tr("%1 songs").replace("%1", String(a.trackCount));
        return a;
    });
    list.sort((a, b) => (b.trackCount - a.trackCount) || a.title.localeCompare(b.title));
    return list;
}

function genresFromTracks(tracks) {
    const map = Object.create(null);
    for (const t of (tracks || [])) {
        const g = String(t?.genre || "").trim();
        if (!g) continue;
        const key = g.toLowerCase();
        if (!map[key]) map[key] = { id: g, title: g, count: 0, thumbnail: String(t.thumbnail || "") };
        map[key].count += 1;
        if (!map[key].thumbnail && t.thumbnail) map[key].thumbnail = String(t.thumbnail);
    }
    const list = Object.keys(map).map(k => map[k]);
    list.sort((a, b) => (b.count - a.count) || a.title.localeCompare(b.title));
    return list;
}

function playlistsFromSource(rawPlaylists, tracksById) {
    const out = [];
    for (const p of (rawPlaylists || [])) {
        if (!p || !p.id) continue;
        const ids = Array.isArray(p.videoIds) ? p.videoIds : [];
        const tracks = [];
        for (const id of ids) {
            const found = tracksById ? tracksById[id] : null;
            if (found) tracks.push(found);
        }
        out.push({
            type: "playlist",
            id: String(p.id),
            playlistId: String(p.id),
            browseId: String(p.id),
            title: String(p.title || tr("Untitled")),
            videoIds: ids.slice(),
            tracks: tracks,
            trackCount: ids.length,
            thumbnail: tracks.length > 0 ? String(tracks[0].thumbnail || "") : "",
            subtitle: ids.length === 1 ? tr("1 song") : tr("%1 songs").replace("%1", String(ids.length))
        });
    }
    return out;
}

function hasFolders(tracks) {
    for (const t of (tracks || [])) {
        if (t && t.folder && String(t.folder).trim().length > 0) return true;
    }
    return false;
}

function rootFolderPaths(configuredFolders, tracks) {
    const seen = Object.create(null);
    const out = [];
    for (const f of (configuredFolders || [])) {
        const p = normalizePath(typeof f === "string" ? f : (f?.path || ""));
        if (p && !seen[p]) {
            seen[p] = true;
            out.push(p);
        }
    }
    if (out.length > 0) return out;

    // Server mode (no configured folders): derive top-level shared directory roots in O(n).
    const firstParts = [];
    let commonSegs = null;
    let hasAbsolute = false;
    for (const t of (tracks || [])) {
        const p = normalizePath(t?.folder || "");
        if (!p || seen[p]) continue;
        seen[p] = true;
        if (p.startsWith("/")) hasAbsolute = true;
        const segs = p.split("/").filter(Boolean);
        if (segs.length === 0) continue;
        if (commonSegs === null) {
            commonSegs = segs.slice();
        } else {
            const limit = Math.min(commonSegs.length, segs.length);
            let i = 0;
            while (i < limit && commonSegs[i] === segs[i]) i++;
            commonSegs.length = i;
        }
        firstParts.push(segs[0]);
    }
    if (commonSegs === null) return [];
    if (commonSegs.length > 0) {
        return [(hasAbsolute ? "/" : "") + commonSegs.join("/")];
    }
    const topSeen = Object.create(null);
    for (const seg of firstParts) {
        const top = (hasAbsolute ? "/" : "") + seg;
        if (!topSeen[top]) {
            topSeen[top] = true;
            out.push(top);
        }
    }
    out.sort();
    return out;
}

function isUnder(folderPath, ancestor) {
    const f = normalizePath(folderPath);
    const a = normalizePath(ancestor);
    if (!a) return true;
    if (f === a) return true;
    return f.startsWith(a === "/" ? "/" : a + "/");
}

function tracksInFolder(tracks, currentPath, recursive) {
    const cur = normalizePath(currentPath);
    if (!cur) return recursive ? (tracks || []).slice() : [];
    const out = [];
    for (const t of (tracks || [])) {
        const tf = normalizePath(t?.folder || "");
        if (recursive ? isUnder(tf, cur) : tf === cur) out.push(t);
    }
    return out;
}

function directSubfolders(tracks, configuredFolders, currentPath) {
    const cur = normalizePath(currentPath);
    const out = Object.create(null);
    if (!cur) {
        const roots = rootFolderPaths(configuredFolders, tracks);
        const cfgByPath = Object.create(null);
        for (const f of (configuredFolders || [])) {
            const p = normalizePath(typeof f === "string" ? f : (f?.path || ""));
            if (p) cfgByPath[p] = f;
        }
        for (const r of roots) {
            const cfg = cfgByPath[r];
            out[r] = {
                path: r,
                name: basename(r),
                count: cfg && typeof cfg.count === "number" ? cfg.count : 0,
                offline: !!(cfg && cfg.offline),
                thumbnail: "",
                hasSubfolders: false,
                _hasCfgCount: !!(cfg && typeof cfg.count === "number")
            };
        }
        // Single O(n) pass over tracks to aggregate counts, thumbnails, and subfolder flags.
        const rootSet = Object.create(null);
        for (const r of roots) rootSet[r] = true;
        for (const t of (tracks || [])) {
            const tf = normalizePath(t?.folder || "");
            if (!tf) continue;
            let matched = "";
            if (rootSet[tf]) {
                matched = tf;
            } else {
                // Walk ancestor prefixes upward to match longest root in O(depth).
                let probe = tf;
                while (probe.length > 0) {
                    const idx = probe.lastIndexOf("/");
                    if (idx < 0) break;
                    probe = idx === 0 ? "/" : probe.slice(0, idx);
                    if (rootSet[probe]) {
                        matched = probe;
                        break;
                    }
                    if (probe === "/") break;
                }
            }
            if (!matched) continue;
            const entry = out[matched];
            if (!entry._hasCfgCount) entry.count += 1;
            if (!entry.thumbnail && t.thumbnail) entry.thumbnail = String(t.thumbnail);
            if (tf !== matched) entry.hasSubfolders = true;
        }
        for (const r of roots) delete out[r]._hasCfgCount;
    } else {
        const prefix = cur === "/" ? "/" : cur + "/";
        for (const t of (tracks || [])) {
            const tf = normalizePath(t?.folder || "");
            if (!tf.startsWith(prefix)) continue;
            const rest = tf.slice(prefix.length);
            if (!rest) continue;
            const seg = rest.split("/")[0];
            if (!seg) continue;
            const childPath = prefix + seg;
            if (!out[childPath]) {
                out[childPath] = {
                    path: childPath,
                    name: seg,
                    count: 0,
                    offline: false,
                    thumbnail: "",
                    hasSubfolders: false
                };
            }
            out[childPath].count += 1;
            if (!out[childPath].thumbnail && t.thumbnail) out[childPath].thumbnail = String(t.thumbnail);
            if (tf !== childPath) out[childPath].hasSubfolders = true;
        }
    }
    const list = Object.keys(out).map(k => out[k]);
    list.sort((a, b) => a.name.localeCompare(b.name));
    return list;
}

function matchingRoot(roots, currentPath) {
    const cur = normalizePath(currentPath);
    let best = "";
    for (const r of (roots || [])) {
        if (isUnder(cur, r) && r.length > best.length) best = r;
    }
    return best;
}

function breadcrumbs(roots, currentPath) {
    const cur = normalizePath(currentPath);
    if (!cur) return [];
    const root = matchingRoot(roots, cur);
    if (!root) return [{ label: basename(cur), path: cur }];
    const crumbs = [{ label: basename(root), path: root }];
    if (cur === root) return crumbs;
    const prefix = root === "/" ? "/" : root + "/";
    const rest = cur.slice(prefix.length).split("/").filter(Boolean);
    let acc = root;
    for (const seg of rest) {
        acc = (acc === "/" ? "/" : acc + "/") + seg;
        crumbs.push({ label: seg, path: acc });
    }
    return crumbs;
}

function parentFolder(roots, currentPath) {
    const cur = normalizePath(currentPath);
    if (!cur) return "";
    const root = matchingRoot(roots, cur);
    if (root && cur === root) return "";
    const idx = cur.lastIndexOf("/");
    if (idx <= 0) return "";
    const parent = cur.slice(0, idx);
    if (root && !isUnder(parent, root)) return "";
    return parent;
}

function filterTracksByChip(tracks, chipId) {
    const list = (tracks || []).slice();
    if (!chipId || chipId === "all") return list;
    if (chipId === "recent") {
        list.sort((a, b) => addedMillis(b.added) - addedMillis(a.added));
        return list;
    }
    if (chipId === "played") {
        list.sort((a, b) => (Number(b.playCount || 0) - Number(a.playCount || 0)));
        return list;
    }
    if (chipId.startsWith("genre:")) {
        const g = chipId.slice(6).toLowerCase();
        return list.filter(t => String(t.genre || "").toLowerCase() === g);
    }
    return list;
}

function searchCatalog(tracks, albums, artists, playlists, query, filter) {
    const q = String(query || "").trim().toLowerCase();
    if (!q) return { items: [], best: null };
    const hit = text => String(text || "").toLowerCase().includes(q);
    let items = [];
    if (filter === "albums") {
        items = (albums || []).filter(a => hit(a.title) || hit(a.artist));
    } else if (filter === "artists") {
        items = (artists || []).filter(a => hit(a.title));
    } else if (filter === "playlists") {
        items = (playlists || []).filter(p => hit(p.title));
    } else {
        items = (tracks || []).filter(t => hit(t.title) || hit(t.artist) || hit(t.album) || hit(t.filename) || hit(t.genre));
    }
    const best = items.length > 0 ? items[0] : null;
    return { items: items, best: best };
}

function isSourceId(id) {
    const s = String(id || "");
    return s.startsWith("local:") || s.startsWith("jf-");
}
