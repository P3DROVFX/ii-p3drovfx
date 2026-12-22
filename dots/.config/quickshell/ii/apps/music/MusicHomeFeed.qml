pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// The endless half of the home, shared by the three layouts. Pages show their own opening
// blocks (the first service sections) and then `blocks`, which grows as the user scrolls.
// Shelves of what the user already knows (MusicFamiliar) come at every other step and need no
// request, so the page grows at once. The other steps ask the backend for one source: the rest of
// the service's home, their moods, songs related to what they play, their artists, charts, genres. When the user's own seeds run
// out, songs and artists found along the way become the next seeds.
//
// Block kinds: because { seed, reason, section } · artist { artist, albums, tracks } ·
// chart { title, playlistId, section } · genre { title, symbol, params, section } ·
// artists | shelf { section }. Every block has a unique `key` and its position `n`.
QtObject {
    id: root

    required property var store
    property var blocks: []
    property bool loading: false
    property bool failed: false
    readonly property bool ended: exhausted || blocks.length >= MusicStyle.feedMaxBlocks
    property bool exhausted: false
    property int revision: 0
    property int errors: 0   // failed requests in a row
    property bool fresh: false   // refreshed by hand: skip the saved pages

    // Never bound: steps mutate them freely.
    property var _state: null

    readonly property var pattern: ["yours", "home", "yours", "song", "mood", "yours", "artist", "chart",
        "yours", "genre", "yours", "home", "song", "yours", "mood", "chartArtists", "yours", "artist", "genre"]

    function reset(): void {
        revision++;
        blocks = [];
        loading = false;
        failed = false;
        exhausted = false;
        errors = 0;
        _state = null;
    }

    // Called by the page when its end is near. Loads until a few blocks were added.
    function more(): void {
        if (loading || failed || ended || !store.homeData || store.tastePending || store.homeStale) return;
        if (!_state) _begin();
        loading = true;
        _run(revision, blocks.length + MusicStyle.feedBatch, 0);
    }

    function retry(): void {
        failed = false;
        errors = 0;
        more();
    }

    function removeItem(feedbackId: string): void {
        blocks = blocks.map(b => {
            const items = b.section?.items || [];
            return items.some(i => i.feedbackId === feedbackId)
                ? Object.assign({}, b, { section: Object.assign({}, b.section, { items: items.filter(i => i.feedbackId !== feedbackId) }) })
                : b;
        });
    }

    function idOf(item): string {
        return String(item?.videoId || item?.playlistId || item?.browseId || "").replace(/^MPLA/, "");
    }

    // ── Seeds ────────────────────────────────────────────────────────────────
    function _begin(): void {
        const s = {
            turn: 0, cursor: String(store.homeData?.feedCursor || ""), homeStarted: false, homeDone: false,
            seen: new Set(), titles: new Set(), songs: [], artists: [], usedSongs: new Set(), usedArtists: new Set(),
            seedArtists: new Set(), genres: null, moods: null, charts: null, chartArtists: null, filtered: !!store.homeFilter
        };
        _state = s;
        store.familiar.begin();
        if (!s.filtered)
            for (const section of store.familiar.opening) for (const item of section.items) s.seen.add(idOf(item));
        for (const section of (store.homeData?.sections || [])) {
            s.titles.add(store.normalizeSectionTitle(section.title));
            for (const item of (section.items || [])) s.seen.add(idOf(item));
        }
        // Yours first: history and liked songs in turn, one per artist, so reasons vary.
        const taste = store.taste;
        const history = taste.history || [];
        const liked = taste.liked || [];
        for (let i = 0; i < Math.max(history.length, liked.length); i++) {
            _addSong(history[i], "played");
            _addSong(liked[i], "liked");
        }
        for (const a of (taste.topArtists || [])) _addArtist(a, "yours");
        for (const section of (store.homeData?.sections || []))
            for (const item of (section.items || [])) {
                if (item.type === "artist") _addArtist(item, "found");
                else if (item.videoId && item.type === "song") _addSong(item, "found");
            }
    }

    function _addSong(item, reason: string): void {
        const s = _state;
        if (!/^[\w-]{11}$/.test(item?.videoId || "") || item.type === "episode" || s.usedSongs.has(item.videoId)) return;
        const artist = store.artistKeys(item)[0] || "";
        if (!artist || s.seedArtists.has(artist) || s.songs.length > 80) return;
        s.seedArtists.add(artist);
        s.usedSongs.add(item.videoId);
        s.songs.push({ item: item, reason: reason });
    }

    function _addArtist(item, reason: string): void {
        const s = _state;
        const id = String(item?.browseId || "").replace(/^MPLA/, "");
        if (!/^UC[\w-]+$/.test(id) || s.usedArtists.has(id) || s.artists.length > 80) return;
        s.usedArtists.add(id);
        s.artists.push({ title: item.title || "", browseId: id, thumbnail: item.fromCover ? "" : item.thumbnail || "", reason: reason });
    }

    // Items not on the page yet; the ones kept are marked as shown.
    function _fresh(items, limit: int, min: int): var {
        const s = _state;
        const out = [];
        const local = new Set();
        for (const item of (items || [])) {
            const id = idOf(item);
            if (!id || s.seen.has(id) || local.has(id)) continue;
            local.add(id);
            out.push(item);
            if (out.length >= limit) break;
        }
        if (out.length < min) return [];
        for (const id of local) s.seen.add(id);
        return out;
    }

    // ── Steps ────────────────────────────────────────────────────────────────
    function _next(): var {
        const s = _state;
        if (s.filtered) return _homeStep();
        for (let i = 0; i < pattern.length; i++) {
            const kind = pattern[s.turn++ % pattern.length];
            const step = kind === "home" ? _homeStep()
                : kind === "song" ? _songStep()
                : kind === "artist" ? _artistStep()
                : kind === "genre" ? _genreStep()
                : kind === "yours" ? _yoursStep()
                : kind === "mood" ? _moodStep()
                : _chartStep(kind);
            if (step) return step;
        }
        return null;
    }

    function _run(rev: int, goal: int, empty: int): void {
        if (rev !== revision) return;
        const step = blocks.length < goal && blocks.length < MusicStyle.feedMaxBlocks ? _next() : null;
        if (!step) {
            if (blocks.length < goal) exhausted = true;
            loading = false;
            return;
        }
        const done = result => {
            if (rev !== revision) return;
            const broken = !result.ok && !["cursor_expired", "notFound"].includes(result.error);
            errors = broken ? errors + 1 : 0;
            if (broken && (errors > 1 || ["network", "expired"].includes(result.error))) {
                // The same step runs again on retry.
                step.undo();
                failed = true;
                loading = false;
                return;
            }
            const made = (result.ok ? step.build(result.data) : step.missed ? step.missed() : []).filter(b => b);
            if (made.length) {
                const n = blocks.length;
                blocks = blocks.concat(made.map((b, i) => Object.assign({ n: n + i, key: b.kind + ":" + (n + i) }, b)));
            }
            const misses = made.length ? 0 : empty + 1;
            if (misses >= MusicStyle.feedMaxMisses) {
                exhausted = true;
                loading = false;
                return;
            }
            Qt.callLater(() => root._run(rev, goal, misses));
        };
        if (!step.params) return done({ ok: true });
        store.backend.call(fresh ? Object.assign({}, step.params, { refresh: true }) : step.params, done);
    }

    // No request: the songs are already here.
    function _yoursStep(): var {
        const s = _state;
        const section = store.signedIn ? store.familiar.next(s.seen) : null;
        if (!section) return null;
        for (const item of section.items) s.seen.add(idOf(item));
        return { undo: () => {}, build: () => [{ kind: "shelf", section: section }] };
    }

    // The user's own mix for a mood: the songs of the service's home under that filter, the ones
    // they know first.
    function _moodStep(): var {
        const s = _state;
        if (!store.signedIn) return null;
        if (!s.moods) {
            const all = store.moods.filter(m => m.symbol !== "podcasts");
            const at = all.length ? Math.floor(Date.now() / 86400000) % all.length : 0;
            s.moods = all.slice(at).concat(all.slice(0, at));
        }
        const mood = s.moods.shift();
        if (!mood) return null;
        return {
            params: { op: "home", filter: mood.id, whole: true, scope: "mood" },
            undo: () => s.moods.unshift(mood),
            build: data => {
                const songs = (data?.sections || []).reduce((list, x) => list.concat(x.items || []), [])
                    .filter(i => i.type === "song" && i.videoId);
                const known = songs.filter(i => store.familiar.knows(i));
                const items = _fresh(known.concat(songs.filter(i => !known.includes(i))), MusicStyle.feedItems, MusicStyle.feedMinItems);
                if (!items.length) return [];
                return [{ kind: "shelf", section: { title: Translation.tr("%1 for you").arg(mood.label),
                    subtitle: Translation.tr("Picked from what you listen to"), items: items, yours: true } }];
            }
        };
    }

    function _homeStep(): var {
        const s = _state;
        // A filtered feed without a cursor has nothing left: an empty cursor would ask for the plain home.
        if (s.homeDone || (s.filtered && !s.cursor)) return null;
        const used = s.cursor;
        const params = { op: "feed", source: "home", limit: MusicStyle.feedItems };
        if (used) params.cursor = used;
        else if (s.homeStarted) return null;
        s.homeStarted = true;
        return {
            params: params,
            undo: () => { s.cursor = used; s.homeStarted = !!used; },
            // Cursors die with the backend process: start over, repeated sections are skipped.
            missed: () => { s.cursor = ""; s.homeStarted = !used ? true : false; s.homeDone = !used || s.filtered; return []; },
            build: data => {
                s.cursor = data?.cursor || "";
                s.homeDone = !s.cursor;
                return (data?.sections || []).map(section => {
                    const title = store.normalizeSectionTitle(section.title);
                    if (s.titles.has(title) || (!s.filtered && store.familiar.takeForgotten(section))) return null;
                    const items = _fresh(section.items, MusicStyle.feedItems, MusicStyle.feedMinItems);
                    if (!items.length) return null;
                    s.titles.add(title);
                    items.forEach(i => i.type === "artist" ? _addArtist(i, "found") : _addSong(i, "found"));
                    return _shelf(section.title, "", items);
                });
            }
        };
    }

    function _shelf(title: string, subtitle: string, items): var {
        if (!items.length) return null;
        const kind = items.every(i => i.type === "artist") ? "artists" : "shelf";
        return { kind: kind, section: { title: title, subtitle: subtitle, items: items } };
    }

    function _songStep(): var {
        const s = _state;
        const seed = s.songs.shift();
        if (!seed) return null;
        const song = seed.item;
        const ownArtist = store.artistKeys(song)[0] || "";
        // Section titles drop "(feat. …)" and "[Live]".
        const name = String(song.title || "").replace(/\s*[(\[].*$/, "") || song.title;
        return {
            params: { op: "feed", source: "song", videoId: song.videoId, limit: MusicStyle.feedItems },
            undo: () => s.songs.unshift(seed),
            build: data => {
                const sections = data?.sections || [];
                const of = type => sections.filter(x => (x.items || []).length && x.items.every(i => i.type === type));
                const out = [];
                const tracks = _fresh(of("song")[0]?.items, MusicStyle.feedItems, MusicStyle.feedMinItems);
                tracks.forEach(t => _addSong(t, "found"));
                if (tracks.length)
                    out.push({ kind: "because", seed: song, reason: seed.reason, section: { title: song.title, items: tracks } });
                const lists = _fresh(of("playlist")[0]?.items, MusicStyle.feedItems, MusicStyle.feedMinItems);
                if (lists.length)
                    out.push(_shelf(Translation.tr("Playlists that go with %1").arg(name), "", lists));
                const artists = _fresh(of("artist")[0]?.items, MusicStyle.feedItems, MusicStyle.feedMinItems);
                artists.forEach(a => _addArtist(a, "found"));
                if (artists.length)
                    out.push(_shelf(Translation.tr("Artists similar to %1").arg(store.subtitle(song).split(", ")[0] || ownArtist), "", artists));
                return out;
            }
        };
    }

    function _artistStep(): var {
        const s = _state;
        const seed = s.artists.shift();
        if (!seed) return null;
        return {
            params: { op: "feed", source: "artist", browseId: seed.browseId, limit: MusicStyle.feedItems },
            undo: () => s.artists.unshift(seed),
            build: data => {
                const sections = data?.sections || [];
                const all = type => sections.filter(x => (x.items || []).length && x.items.every(i => i.type === type))
                    .reduce((list, x) => list.concat(x.items), []);
                const name = data?.artist?.title || seed.title;
                const out = [];
                const albums = _fresh(all("album"), MusicStyle.feedItems, 3);
                const tracks = _fresh(all("song"), MusicStyle.feedItems, 1);
                if (albums.length)
                    out.push({
                        kind: "artist", reason: seed.reason, albums: albums, tracks: tracks,
                        artist: { type: "artist", title: name, browseId: seed.browseId, thumbnail: data?.artist?.thumbnail || seed.thumbnail },
                        section: { title: name, items: albums }
                    });
                const fans = _fresh(all("artist"), MusicStyle.feedItems, MusicStyle.feedMinItems);
                fans.forEach(a => _addArtist(a, "found"));
                if (fans.length)
                    out.push(_shelf(Translation.tr("Fans of %1 also listen to").arg(name), "", fans));
                return out;
            }
        };
    }

    // Local charts: the service lists chart playlists and artists; the songs come from the playlists.
    function _chartStep(kind: string): var {
        const s = _state;
        if (!s.charts)
            return {
                params: { op: "feed", source: "charts", limit: MusicStyle.feedItems },
                undo: () => { s.turn--; },
                missed: () => { s.charts = []; s.chartArtists = []; return []; },
                build: data => {
                    const items = (data?.sections || []).reduce((list, x) => list.concat(x.items || []), []);
                    s.charts = items.filter(i => i.playlistId);
                    s.chartArtists = items.filter(i => i.type === "artist");
                    s.turn--;   // the same turn again, now with the lists
                    return [];
                }
            };
        if (kind === "chartArtists") {
            const artists = s.chartArtists;
            s.chartArtists = [];
            if (artists.length < MusicStyle.feedMinItems) return null;
            // Already loaded: no request, the block goes in with the next step's.
            artists.forEach(a => s.seen.add(idOf(a)));
            const block = _shelf(Translation.tr("Top artists where you are"), Translation.tr("This week's chart"), artists);
            blocks = blocks.concat([Object.assign({ n: blocks.length, key: "artists:" + blocks.length, ranked: true }, block)]);
            return null;
        }
        const list = s.charts.shift();
        if (!list) return null;
        return {
            params: { op: "page", playlistId: list.playlistId, limit: MusicStyle.feedChartItems, guest: true },
            undo: () => s.charts.unshift(list),
            build: data => {
                // A chart keeps its whole order: songs seen elsewhere still hold their rank.
                const items = (data?.items || []).filter(i => i.videoId);
                if (items.length < MusicStyle.feedMinItems) return [];
                items.forEach(i => s.seen.add(idOf(i)));
                return [{ kind: "chart", title: list.title, playlistId: list.playlistId, section: { title: list.title, items: items } }];
            }
        };
    }

    function _genreStep(): var {
        const s = _state;
        if (!s.genres)
            return {
                params: { op: "feed", source: "genres", limit: 50 },
                undo: () => { s.turn--; },
                missed: () => { s.genres = []; return []; },
                build: data => {
                    // Genres the service already puts on this user's home come first, then a
                    // different order every day, moods and genres in turn.
                    const day = Math.floor(Date.now() / 86400000);
                    const lists = (data?.sections || []).map(x => {
                        const items = Array.from(x.items || []);
                        const at = items.length ? day * 5 % items.length : 0;
                        return items.slice(at).concat(items.slice(0, at));
                    });
                    const mixed = [];
                    for (let i = 0; i < Math.max(0, ...lists.map(l => l.length)); i++)
                        for (const l of lists) if (l[i]) mixed.push(l[i]);
                    const near = g => s.titles.has(store.normalizeSectionTitle(g.title));
                    s.genres = mixed.filter(near).concat(mixed.filter(g => !near(g)));
                    s.turn--;
                    return [];
                }
            };
        const genre = s.genres.shift();
        if (!genre) return null;
        return {
            params: { op: "feed", source: "genre", params: genre.params, limit: MusicStyle.feedItems },
            undo: () => s.genres.unshift(genre),
            build: data => {
                const sections = data?.sections || [];
                const all = type => sections.filter(x => (x.items || []).length && x.items.every(i => i.type === type))
                    .reduce((list, x) => list.concat(x.items), []);
                const out = [];
                const lists = _fresh(all("playlist"), MusicStyle.feedItems, MusicStyle.feedMinItems);
                if (lists.length)
                    out.push({
                        kind: "genre", title: genre.title, params: genre.params, symbol: store.moodIcon(genre.title),
                        section: { title: genre.title, items: lists }
                    });
                const albums = _fresh(all("album"), MusicStyle.feedItems, MusicStyle.feedMinItems);
                if (albums.length)
                    out.push(_shelf(Translation.tr("%1 albums").arg(genre.title), "", albums));
                return out;
            }
        };
    }
}
