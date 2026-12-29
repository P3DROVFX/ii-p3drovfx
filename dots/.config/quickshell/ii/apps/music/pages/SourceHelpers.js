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

// A folder as a set to mix; the prefix tells its source, like every other id.
function folderSetId(sourceId, path) {
    const clean = normalizePath(path);
    return clean ? String(sourceId || "local") + ":folder:" + clean : "";
}

function basename(p) {
    const clean = normalizePath(p);
    if (!clean) return "";
    if (clean === "/") return "/";
    const idx = clean.lastIndexOf("/");
    return idx >= 0 ? clean.slice(idx + 1) : clean;
}

function albumReleaseFolder(folder) {
    let f = normalizePath(folder);
    if (!f) return "";
    const base = basename(f);
    if (/^(?:disc|disk|cd|disco|side)\s*\d+$/i.test(base)) {
        const idx = f.lastIndexOf("/");
        if (idx > 0) f = f.slice(0, idx);
        else if (idx === 0) f = "/";
    }
    return f;
}

function albumKey(artist, album, track, sourceId) {
    const src = String(sourceId || "local");
    if (track && typeof track === "object") {
        const synthesizedPrefix = src + ":album:";
        const explicitId = String(track.rawAlbumId || "").trim()
            || (track.albumId && !String(track.albumId).startsWith(synthesizedPrefix) ? String(track.albumId).trim() : "");
        if (explicitId) return src + "\u0000id\u0000" + explicitId;
        const a = String(track.albumArtist || artist || "").trim().toLowerCase();
        const b = String(track.album || album || "").trim().toLowerCase();
        const ed = String(track.edition || "").trim().toLowerCase();
        const relFolder = albumReleaseFolder(track.folder || "").toLowerCase();
        return a + "\u0000" + b + "\u0000" + ed + "\u0000" + relFolder;
    }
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

function naturalCompare(a, b) {
    return String(a || "").localeCompare(String(b || ""), undefined, { numeric: true, sensitivity: "base" });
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
        const albumArtist = String(base.albumArtist || "").trim();
        const album = String(base.album || "").trim();
        const rawAlbumId = String(base.albumId || "").trim();
        const discNumber = Number(base.discNumber ?? base.disc ?? 0) || 0;
        const trackNumber = Number(base.trackNumber ?? base.track ?? 0) || 0;
        const dur = Number(base.durationSeconds ?? base.duration ?? 0) || 0;
        const item = Object.assign({}, base, {
            videoId: videoId,
            id: videoId,
            title: String(base.title || base.filename || tr("Untitled")),
            artist: artist,
            albumArtist: albumArtist,
            artists: Array.isArray(base.artists) && base.artists.length > 0 ? base.artists : (artist ? [artist] : []),
            artistIds: Array.isArray(base.artistIds) && base.artistIds.length > 0 ? base.artistIds : (artist ? [src + ":artist:" + encodeURIComponent(artist)] : []),
            album: album,
            rawAlbumId: rawAlbumId,
            albumId: rawAlbumId || albumIdFor(src, albumArtist || artist, album),
            discNumber: discNumber,
            trackNumber: trackNumber,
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

// Groups albums by source+albumId when available, otherwise (albumArtist, album, edition, releaseFolder),
// using a null-prototype map so untrusted metadata keys and homonymous releases never collide.
function albumsFromTracks(tracks, sourceId) {
    const map = Object.create(null);
    const src = String(sourceId || "local");
    for (const t of (tracks || [])) {
        const name = String(t?.album || "").trim();
        if (!name) continue;
        const artist = String(t?.artist || "").trim();
        const albumArtist = String(t?.albumArtist || "").trim();
        const displayArtist = albumArtist || artist;
        const key = albumKey(displayArtist, name, t, src);
        if (!map[key]) {
            const synthesizedPrefix = src + ":album:";
            const explicitId = String(t.rawAlbumId || "").trim()
                || (t.albumId && !String(t.albumId).startsWith(synthesizedPrefix) ? String(t.albumId).trim() : "");
            const ed = String(t.edition || "").trim();
            const relFolder = albumReleaseFolder(t.folder || "");
            const id = explicitId
                ? explicitId
                : (albumIdFor(src, displayArtist, name)
                    + (ed ? ":" + encodeURIComponent(ed) : "")
                    + (relFolder ? ":" + encodeURIComponent(relFolder) : ""));
            map[key] = {
                type: "album",
                browseId: id,
                id: id,
                title: name,
                artist: displayArtist,
                albumArtist: albumArtist,
                artists: displayArtist ? [displayArtist] : [],
                artistIds: displayArtist ? [src + ":artist:" + encodeURIComponent(displayArtist)] : [],
                thumbnail: String(t.thumbnail || ""),
                added: addedMillis(t.added),
                tracks: [],
                _artists: Object.create(null)
            };
        }
        const entry = map[key];
        entry.tracks.push(t);
        if (artist) entry._artists[artist.toLowerCase()] = artist;
        if (!entry.albumArtist && albumArtist) {
            entry.albumArtist = albumArtist;
            entry.artist = albumArtist;
            entry.artists = [albumArtist];
            entry.artistIds = [src + ":artist:" + encodeURIComponent(albumArtist)];
        }
        if (!entry.thumbnail && t.thumbnail) entry.thumbnail = String(t.thumbnail);
        const ts = addedMillis(t.added);
        if (ts > entry.added) entry.added = ts;
    }
    const list = Object.keys(map).map(k => {
        const a = map[k];
        if (!a.albumArtist && Object.keys(a._artists).length > 1) {
            a.artist = tr("Various Artists");
        }
        delete a._artists;
        a.tracks.sort((x, y) => {
            const dx = Number(x.discNumber || x.disc || 0) > 0 ? Number(x.discNumber || x.disc) : 1;
            const dy = Number(y.discNumber || y.disc || 0) > 0 ? Number(y.discNumber || y.disc) : 1;
            if (dx !== dy) return dx - dy;
            const tx = Number(x.trackNumber || x.track || 0) > 0 ? Number(x.trackNumber || x.track) : 999999;
            const ty = Number(y.trackNumber || y.track || 0) > 0 ? Number(y.trackNumber || y.track) : 999999;
            if (tx !== ty) return tx - ty;
            return naturalCompare(x.filename || x.title, y.filename || y.title);
        });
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

function decadesFromTracks(tracks) {
    const counts = Object.create(null);
    for (const t of (tracks || [])) {
        const raw = t?.year ?? t?.date ?? "";
        const n = Number(raw);
        let y = (isFinite(n) && n >= 1000 && n <= 2100) ? Math.floor(n) : 0;
        if (!y && raw) {
            const m = String(raw).match(/(?:^|\D)(\d{4})(?:\D|$)/);
            if (m) {
                const parsed = Number(m[1]);
                if (parsed >= 1000 && parsed <= 2100) y = parsed;
            }
        }
        if (!y) continue;
        const dec = Math.floor(y / 10) * 10;
        counts[dec] = (counts[dec] || 0) + 1;
    }
    return Object.keys(counts)
        .map(k => ({ decade: Number(k), count: counts[k] }))
        .sort((a, b) => b.decade - a.decade);
}

function playlistsFromSource(rawPlaylists, tracksById) {
    const out = [];
    for (const p of (rawPlaylists || [])) {
        if (!p || !p.id) continue;
        const ids = Array.isArray(p.videoIds) ? p.videoIds : [];
        const entryIds = Array.isArray(p.entryIds) ? p.entryIds : [];
        const tracks = [];
        let availableCount = 0;
        let thumb = "";
        for (let i = 0; i < ids.length; i++) {
            const id = String(ids[i] || "");
            const entryId = i < entryIds.length && entryIds[i] != null ? String(entryIds[i]) : "";
            const found = (tracksById && id) ? tracksById[id] : null;
            if (found) {
                const cloned = Object.assign({}, found, {
                    playlistIndex: i,
                    entryId: entryId
                });
                tracks.push(cloned);
                if (cloned.available !== false) availableCount += 1;
                if (!thumb && cloned.thumbnail) thumb = String(cloned.thumbnail);
            } else {
                tracks.push({
                    type: "song",
                    id: id,
                    videoId: id,
                    playlistIndex: i,
                    entryId: entryId,
                    title: tr("Unavailable song"),
                    artist: "",
                    album: "",
                    thumbnail: "",
                    duration: 0,
                    durationSeconds: 0,
                    durationMs: 0,
                    available: false,
                    missing: true
                });
            }
        }
        const totalCount = ids.length;
        const unavailableCount = Math.max(0, totalCount - availableCount);
        const readOnly = p.readOnly === true || p.editable === false;
        const baseSub = totalCount === 1 ? tr("1 song") : tr("%1 songs").replace("%1", String(totalCount));
        const subtitle = unavailableCount > 0
            ? baseSub + " · " + (unavailableCount === 1 ? tr("1 unavailable") : tr("%1 unavailable").replace("%1", String(unavailableCount)))
            : baseSub;
        const pl = {
            type: "playlist",
            id: String(p.id),
            playlistId: String(p.id),
            browseId: String(p.id),
            title: String(p.title || tr("Untitled")),
            videoIds: ids.slice(),
            entryIds: entryIds.slice(),
            tracks: tracks,
            trackCount: totalCount,
            totalCount: totalCount,
            availableCount: availableCount,
            unavailableCount: unavailableCount,
            readOnly: readOnly,
            thumbnail: thumb,
            subtitle: subtitle
        };
        if (typeof p.editable === "boolean") pl.editable = p.editable;
        else if (p.readOnly === true) pl.editable = false;
        if (typeof p.canDelete === "boolean") pl.canDelete = p.canDelete;
        else if (p.readOnly === true) pl.canDelete = false;
        out.push(pl);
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

const _nonAsciiRe = /[^\x00-\x7f]/;
const _wsRe = /\s{2,}|[\t\r\n\v\f]/;
const _diacriticRe = /[\u0300-\u036f]/g;
const _wsCollapseRe = /\s+/g;

function normalizeSearchText(text) {
    if (!text) return "";
    let s = typeof text === "string" ? text : String(text);
    if (!s) return "";
    if (_nonAsciiRe.test(s))
        s = s.normalize("NFD").replace(_diacriticRe, "");
    s = s.toLowerCase();
    if (_wsRe.test(s))
        s = s.replace(_wsCollapseRe, " ");
    return s.trim();
}

function scoreField(normVal, nq, tokens, tokLen, exactW, prefixW, subW, tokPrefixW) {
    if (!normVal) return 0;
    if (normVal === nq) return exactW;
    if (normVal.startsWith(nq)) return prefixW;
    let s = normVal.indexOf(nq) >= 0 ? subW : 0;
    for (let i = 0; i < tokLen; i++) {
        const tok = tokens[i];
        if (normVal.startsWith(tok) || normVal.indexOf(" " + tok) >= 0) s += tokPrefixW;
    }
    return s;
}

function scoreNormalizedFields(title, artist, album, filename, genre, hay, nq, tokens, tokLen) {
    for (let i = 0; i < tokLen; i++) {
        if (hay.indexOf(tokens[i]) < 0) return 0;
    }
    let score = 1;
    score += scoreField(title, nq, tokens, tokLen, 1000, 600, 350, 80);
    score += scoreField(artist, nq, tokens, tokLen, 400, 250, 150, 40);
    score += scoreField(album, nq, tokens, tokLen, 200, 120, 80, 25);
    if (filename && filename.indexOf(nq) >= 0) score += 30;
    if (genre && genre.indexOf(nq) >= 0) score += 20;
    return score;
}

function scoreNormalizedSimple(primary, secondary, hay, nq, tokens, tokLen) {
    for (let i = 0; i < tokLen; i++) {
        if (hay.indexOf(tokens[i]) < 0) return 0;
    }
    let score = 1;
    score += scoreField(primary, nq, tokens, tokLen, 1000, 600, 350, 80);
    if (secondary) score += scoreField(secondary, nq, tokens, tokLen, 400, 250, 150, 40);
    return score;
}

function buildSearchIndex(items, mode) {
    const list = items || [];
    const len = list.length;
    const out = [];
    const kind = String(mode || "tracks");
    if (kind === "tracks") {
        for (let i = 0; i < len; i++) {
            const t = list[i];
            if (!t || typeof t !== "object") continue;
            const id = t.videoId || t.id;
            if (!id) continue;
            const titleSrc = t.title || t.filename || "";
            const title = titleSrc ? normalizeSearchText(titleSrc) : normalizeSearchText(tr("Untitled"));
            const artist = t.artist ? normalizeSearchText(t.artist) : "";
            const album = t.album ? normalizeSearchText(t.album) : "";
            const filename = t.filename ? normalizeSearchText(t.filename) : "";
            const genre = t.genre ? normalizeSearchText(t.genre) : "";
            out.push({
                id: String(id),
                item: t,
                title: title,
                artist: artist,
                album: album,
                filename: filename,
                genre: genre,
                hay: title + " " + artist + " " + album + " " + filename + " " + genre
            });
        }
        return out;
    }
    const secondaryKey = kind === "albums" ? "artist" : "";
    for (let i = 0; i < len; i++) {
        const item = list[i];
        if (!item) continue;
        const primary = item.title ? normalizeSearchText(item.title) : "";
        const secondary = secondaryKey && item[secondaryKey] ? normalizeSearchText(item[secondaryKey]) : "";
        out.push({
            item: item,
            primary: primary,
            secondary: secondary,
            hay: secondary ? (primary + " " + secondary) : primary
        });
    }
    return out;
}

function searchTrackIndex(index, query, limit, excludeIds) {
    const nq = normalizeSearchText(query);
    if (!nq || !index || index.length === 0) return [];
    const tokens = nq.split(" ").filter(Boolean);
    const tokLen = tokens.length;
    const max = Number(limit || 0);
    const scored = [];
    const len = index.length;
    for (let i = 0; i < len; i++) {
        const entry = index[i];
        if (excludeIds && entry.id && excludeIds[entry.id]) continue;
        const s = scoreNormalizedFields(entry.title, entry.artist, entry.album, entry.filename, entry.genre, entry.hay, nq, tokens, tokLen);
        if (s > 0) scored.push({ item: entry.item, score: s });
    }
    scored.sort((a, b) => (b.score - a.score) || String(a.item.title || "").localeCompare(String(b.item.title || "")));
    const outLen = max > 0 ? Math.min(max, scored.length) : scored.length;
    const out = new Array(outLen);
    for (let i = 0; i < outLen; i++) out[i] = scored[i].item;
    return out;
}

function searchSimpleIndex(index, query, limit) {
    const nq = normalizeSearchText(query);
    if (!nq || !index || index.length === 0) return [];
    const tokens = nq.split(" ").filter(Boolean);
    const tokLen = tokens.length;
    const max = Number(limit || 0);
    const scored = [];
    const len = index.length;
    for (let i = 0; i < len; i++) {
        const entry = index[i];
        const s = scoreNormalizedSimple(entry.primary, entry.secondary, entry.hay, nq, tokens, tokLen);
        if (s > 0) scored.push({ item: entry.item, score: s });
    }
    scored.sort((a, b) => (b.score - a.score) || String(a.item.title || "").localeCompare(String(b.item.title || "")));
    const outLen = max > 0 ? Math.min(max, scored.length) : scored.length;
    const out = new Array(outLen);
    for (let i = 0; i < outLen; i++) out[i] = scored[i].item;
    return out;
}

function scoreTrack(t, nq, tokens) {
    const title = normalizeSearchText(t.title);
    const artist = normalizeSearchText(t.artist);
    const album = normalizeSearchText(t.album);
    const filename = normalizeSearchText(t.filename);
    const genre = normalizeSearchText(t.genre);
    const hay = title + " " + artist + " " + album + " " + filename + " " + genre;
    return scoreNormalizedFields(title, artist, album, filename, genre, hay, nq, tokens, tokens.length);
}

function scoreSimple(item, nq, tokens, primaryKey, secondaryKey) {
    const primary = normalizeSearchText(item?.[primaryKey]);
    const secondary = secondaryKey ? normalizeSearchText(item?.[secondaryKey]) : "";
    const hay = secondary ? (primary + " " + secondary) : primary;
    return scoreNormalizedSimple(primary, secondary, hay, nq, tokens, tokens.length);
}

function searchTracks(tracks, query, limit) {
    const nq = normalizeSearchText(query);
    if (!nq) return [];
    const tokens = nq.split(" ").filter(Boolean);
    const max = Number(limit || 0);
    const scored = [];
    for (const t of (tracks || [])) {
        if (!t) continue;
        const s = scoreTrack(t, nq, tokens);
        if (s > 0) scored.push({ item: t, score: s });
    }
    scored.sort((a, b) => (b.score - a.score) || String(a.item.title || "").localeCompare(String(b.item.title || "")));
    const items = scored.map(x => x.item);
    return max > 0 ? items.slice(0, max) : items;
}

function searchCatalog(tracks, albums, artists, playlists, query, filter) {
    const nq = normalizeSearchText(query);
    if (!nq) return { items: [], best: null };
    const tokens = nq.split(" ").filter(Boolean);
    let items = [];
    if (filter === "albums") {
        const scored = [];
        for (const a of (albums || [])) {
            const s = scoreSimple(a, nq, tokens, "title", "artist");
            if (s > 0) scored.push({ item: a, score: s });
        }
        scored.sort((a, b) => (b.score - a.score) || String(a.item.title || "").localeCompare(String(b.item.title || "")));
        items = scored.map(x => x.item);
    } else if (filter === "artists") {
        const scored = [];
        for (const a of (artists || [])) {
            const s = scoreSimple(a, nq, tokens, "title", "");
            if (s > 0) scored.push({ item: a, score: s });
        }
        scored.sort((a, b) => (b.score - a.score) || String(a.item.title || "").localeCompare(String(b.item.title || "")));
        items = scored.map(x => x.item);
    } else if (filter === "playlists") {
        const scored = [];
        for (const p of (playlists || [])) {
            const s = scoreSimple(p, nq, tokens, "title", "");
            if (s > 0) scored.push({ item: p, score: s });
        }
        scored.sort((a, b) => (b.score - a.score) || String(a.item.title || "").localeCompare(String(b.item.title || "")));
        items = scored.map(x => x.item);
    } else {
        items = searchTracks(tracks, query, 0);
    }
    const best = items.length > 0 ? items[0] : null;
    return { items: items, best: best };
}

function isSourceId(id) {
    const s = String(id || "");
    return s.startsWith("local:") || s.startsWith("jf-");
}
