pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import qs.modules.common
import qs.services
import qs.music
import "MusicFamiliarLogic.js" as Logic

// The familiar half of the home: shelves of songs and albums the user already likes, saved or
// plays. `opening` goes among the first sections of the three layouts; `next()` keeps dealing
// shelves to the endless feed, without a request.
//
// The likes and the library are read page by page behind the first home and kept in
// music-familiar.json, so the next start deals from all of them at once. What is on the page only
// changes with the page itself (deal), never when the reading ends.
QtObject {
    id: root
    required property var store
    property var opening: []            // sections: { id, title, subtitle, items, yours }
    readonly property bool dealt: opening.length > 0

    // Never bound.
    property var _saved: null           // { at, liked, library, history }
    property var _songs: []
    property var _ids: ({})
    property var _names: ({})
    property var _seen: ({})
    property int _turn: 0
    property int _salt: 0
    property int _revision: 0
    property bool _collecting: false
    property bool _loaded: false
    property bool stale: false          // refreshed by hand: the next home gets other shelves

    readonly property int likedMax: 600
    readonly property int libraryMax: 300
    readonly property int historyMax: 200
    readonly property int keepMs: 6 * 3600 * 1000

    // Changes by the day and with every refresh by hand.
    function _seed(): int { return (Math.floor(Date.now() / 86400000) * 31 + _salt) % 2147483647; }

    function reshuffle(): void {
        _salt = Math.floor(Math.random() * 1000000);
        stale = true;
    }

    function clear(): void {
        _revision++;
        _collecting = false;
        _saved = null;
        _songs = [];
        _ids = {};
        _names = {};
        _seen = {};
        opening = [];
        _loaded = true;
        file.setText("{}");
    }

    // Songs of the taste (always current) and of the last full reading.
    function _index(): void {
        _load();
        const taste = store.tasteData;
        const both = (now, then) => Array.from(now || []).concat(then || []);
        _songs = Logic.index({
            liked: both(taste?.liked, _saved?.liked), library: _saved?.library || [],
            history: both(taste?.history, _saved?.history),
            counted: MusicStats.topTracks("all", 300, MusicStats.onlineOnly)
        });
        _ids = {};
        _names = {};
        for (const s of _songs) {
            _ids[s.item.videoId] = true;
            _names[s.artist] = true;
        }
    }

    // Songs the user likes, saved or plays, for the mixer to find company for a song.
    function songs(): var {
        _index();
        return _songs.map(s => s.item);
    }

    // New opening shelves for a home about to be shown. Its own songs are left to it.
    function deal(home, except = null): void {
        _index();
        stale = false;
        const seen = {};
        for (const section of (home?.sections || []))
            if (section !== except) for (const item of (section.items || [])) if (item.videoId || item.browseId) seen[item.videoId || item.browseId] = true;
        opening = Logic.opening(_songs, _seed(), seen, Date.now(), _saved?.forgotten).map(_section);
        begin();
    }

    // The service's own "Forgotten favorites" is short and far down the page: its items open ours,
    // near the top, from the next deal on. True when ours stands in for it.
    function isForgotten(section): bool {
        return /^(forgotten favou?rites|favorit[oa]s esquecid[oa]s)$/.test(store.normalizeSectionTitle(section?.title));
    }
    function takeForgotten(section): bool {
        if (!store.signedIn || !isForgotten(section)) return false;
        _load();
        const items = Array.from(section.items || []).map(i => Object.assign({}, i, { feedbackId: undefined }));
        _saved = Object.assign({ at: 0, liked: [], library: [], history: [] }, _saved, { forgotten: items });
        file.setText(JSON.stringify(_saved));
        return opening.some(s => s.id === "while");
    }

    // The endless feed starts over: only the opening shelves are taken.
    function begin(): void {
        _turn = 0;
        _seen = {};
        for (const section of opening) for (const item of section.items) _seen[item.videoId || item.browseId || item.playlistId] = true;
    }

    // By the song or by who made it.
    function knows(item): bool {
        return _ids[item?.videoId] === true || store.artistKeys(item).some(k => _names[k] === true);
    }

    // One more shelf of what is not in `shown` (a Set of ids), or null.
    function next(shown): var {
        if (!_songs.length) _index();
        for (const id of shown) _seen[id] = true;
        const made = Logic.next(_songs, _seed(), _turn, _seen);
        _turn++;
        return made ? _section(made) : null;
    }

    function _section(shelf): var {
        const names = shelf.names;
        const text = {
            repeat: [Translation.tr("On repeat"), Translation.tr("What you play the most on this computer")],
            favorites: [Translation.tr("Your favorites"), Translation.tr("From the artists you listen to the most")],
            while: [Translation.tr("Forgotten favorites"), Translation.tr("Songs you like and have not played lately")],
            albums: [Translation.tr("Albums with songs you like"), ""],
            library: [Translation.tr("Saved in your library"), Translation.tr("Songs you kept for later")],
            variety: [Translation.tr("A bit of everything you like"), Translation.tr("One song from each artist")],
            artist: [Translation.tr("%1 songs you know").arg(shelf.name), Translation.tr("From your likes, library and history")],
            old: [Translation.tr("Liked a long time ago"), Translation.tr("Some of your first likes")],
            mix: [names.length > 1 ? Translation.tr("%1, %2 and more").arg(names[0]).arg(names[1]) : names[0] || "", Translation.tr("A mix of songs you know")]
        }[shelf.id];
        return { id: shelf.id, title: text[0], subtitle: text[1], items: shelf.items, yours: true };
    }

    // ── Reading everything, a page at a time ─────────────────────────────────
    function collect(force = false): void {
        if (_collecting || !store.signedIn) return;
        _load();
        if (!force && _saved?.at && Date.now() - _saved.at < keepMs) return;
        _collecting = true;
        const rev = ++_revision;
        const found = { at: Date.now(), liked: [], library: [], history: [] };
        let broken = false;
        const steps = [["liked", "liked", "", likedMax], ["history", "history", "", historyMax], ["library", "library", "songs", libraryMax]];
        // In turn, so the user's own requests always find a free slot.
        const read = (cursor) => {
            if (!steps.length) {
                _collecting = false;
                if (!found.liked.length && !found.library.length && !found.history.length) return;
                if (broken && _saved?.at) return;
                if (broken) found.at = 0;   // incomplete: better than nothing, read again next time
                found.forgotten = _saved?.forgotten || [];
                _saved = found;
                file.setText(JSON.stringify(found));
                _index();   // the endless feed goes on from all of it
                return;
            }
            const [key, page, filter, max] = steps[0];
            store.backend.browse(page, {}, filter, cursor, result => {
                if (rev !== _revision) return;
                if (!result.ok) broken = true;
                const items = result.ok ? Array.from(result.data?.items || []) : [];
                found[key] = found[key].concat(items.filter(i => i.videoId).map(Logic.slim));
                const more = result.ok && items.length && result.data?.cursor && result.data?.hasMore !== false && found[key].length < max;
                if (!more) steps.shift();
                Qt.callLater(read, more ? result.data.cursor : "");
            });
        };
        read("");
    }

    readonly property FileView file: FileView {
        path: Directories.appsState + "/music-familiar.json"
        printErrors: false
        atomicWrites: true
        blockLoading: true
    }
    function _load(): void {
        if (_loaded) return;
        _loaded = true;
        try {
            const data = JSON.parse(file.text());
            if (Array.isArray(data?.liked)) _saved = data;
        } catch (_) {}
    }
}
