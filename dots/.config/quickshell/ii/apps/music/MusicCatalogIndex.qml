pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.music
import "pages/SourceHelpers.js" as SH

// Shared per-source normalized catalog cache, groupings, and reusable search index.
// Keeps zero memory for online/empty sources, discards everything on source switch,
// updates playCount in place without rebuilding the index, and avoids per-keystroke
// or per-filter regeneration across Home, Library, Collection, Artist, Explore,
// Moods, Search, and MusicSources.searchLocal.
Singleton {
    id: root

    property string activeSource: ""
    property int catalogVersion: 0
    property int playlistsVersion: 0
    property int historyVersion: 0
    property int playCountVersion: 0

    // Diagnostics for isolated tests/benchmarks (plain JS fields inside _state).
    readonly property var _state: ({
        source: "",
        rawTracksRef: null,
        rawPlaylistsRef: null,
        rawHistoryRef: null,
        tracks: null,
        tracksById: null,
        albums: null,
        albumsById: null,
        albumsByTitle: null,
        artists: null,
        artistTracksById: null,
        artistTracksByName: null,
        playlists: null,
        playlistsById: null,
        genres: null,
        decades: null,
        history: null,
        rootFoldersKey: null,
        rootFolders: null,
        mostPlayed: null,
        mostPlayedLimit: 0,
        trackSearchIndex: null,
        trackIndexIsNormalized: false,
        albumSearchIndex: null,
        artistSearchIndex: null,
        playlistSearchIndex: null,
        // counters
        normalizeBuilds: 0,
        albumBuilds: 0,
        artistBuilds: 0,
        playlistBuilds: 0,
        trackIndexBuilds: 0,
        playCountPatches: 0
    })

    function _sourceId(): string {
        if (MusicSources.online) return "";
        const cur = String(MusicSources.current || "");
        if (!cur || cur === "online" || cur === "server") return "";
        return cur;
    }

    function _clearTrackDerived(s): void {
        s.tracks = null;
        s.tracksById = null;
        s.albums = null;
        s.albumsById = null;
        s.albumsByTitle = null;
        s.artists = null;
        s.artistTracksById = null;
        s.artistTracksByName = null;
        s.genres = null;
        s.decades = null;
        s.rootFoldersKey = null;
        s.rootFolders = null;
        s.mostPlayed = null;
        s.mostPlayedLimit = 0;
        s.trackSearchIndex = null;
        s.trackIndexIsNormalized = false;
        s.albumSearchIndex = null;
        s.artistSearchIndex = null;
    }

    function _clearPlaylistDerived(s): void {
        s.playlists = null;
        s.playlistsById = null;
        s.playlistSearchIndex = null;
    }

    function _clearAll(s): void {
        s.rawTracksRef = null;
        s.rawPlaylistsRef = null;
        s.rawHistoryRef = null;
        _clearTrackDerived(s);
        _clearPlaylistDerived(s);
        s.history = null;
    }

    function _onlyPlayCountDiff(prev, next): bool {
        if (!Array.isArray(prev) || !Array.isArray(next) || prev.length !== next.length)
            return false;
        let diffs = 0;
        for (let i = 0; i < prev.length; i++) {
            const a = prev[i];
            const b = next[i];
            if (a === b) continue;
            if (!a || !b || typeof a !== "object" || typeof b !== "object")
                return false;
            const idA = String(a.videoId || a.id || "");
            const idB = String(b.videoId || b.id || "");
            if (!idA || idA !== idB) return false;
            const keysA = Object.keys(a);
            const keysB = Object.keys(b);
            if (keysA.length !== keysB.length) return false;
            for (let k = 0; k < keysA.length; k++) {
                const key = keysA[k];
                if (key === "playCount") continue;
                if (a[key] !== b[key]) return false;
            }
            diffs++;
        }
        return diffs > 0;
    }

    function _patchPlayCounts(s, prev, next): void {
        const tracks = s.tracks;
        const byId = s.tracksById;
        const idx = s.trackSearchIndex;
        const patchIdx = (tracks === null && idx !== null);
        if (!tracks && !patchIdx) return;
        let patched = false;
        let idxChanged = null;
        for (let i = 0; i < prev.length; i++) {
            const a = prev[i];
            const b = next[i];
            if (a === b) continue;
            const id = String(b?.videoId || b?.id || "");
            const pc = Number(b?.playCount || 0) || 0;
            if (tracks) {
                const target = (byId && id) ? byId[id] : tracks[i];
                if (target && target.playCount !== pc) {
                    target.playCount = pc;
                    patched = true;
                }
            }
            if (patchIdx && id) {
                if (!idxChanged) idxChanged = Object.create(null);
                idxChanged[id] = b;
            }
        }
        if (idxChanged) {
            for (let i = 0; i < idx.length; i++) {
                const entry = idx[i];
                const rep = entry && entry.id ? idxChanged[entry.id] : null;
                if (rep && entry.item !== rep) {
                    entry.item = rep;
                    patched = true;
                }
            }
        }
        s.rawTracksRef = next;
        if (patched) {
            s.mostPlayed = null;
            s.mostPlayedLimit = 0;
            s.playCountPatches++;
            root.playCountVersion++;
        }
    }

    function sync(): void {
        const s = root._state;
        const src = _sourceId();
        if (src !== s.source) {
            s.source = src;
            _clearAll(s);
            root.activeSource = src;
            if (src) {
                s.rawTracksRef = MusicSources.tracks;
                s.rawPlaylistsRef = MusicSources.playlists;
                s.rawHistoryRef = MusicSources.history;
            }
            root.catalogVersion++;
            root.playlistsVersion++;
            root.historyVersion++;
            root.playCountVersion++;
            return;
        }
        if (!src) return;

        const curTracks = MusicSources.tracks;
        if (curTracks !== s.rawTracksRef) {
            if ((s.tracks !== null || s.trackSearchIndex !== null) && _onlyPlayCountDiff(s.rawTracksRef, curTracks)) {
                _patchPlayCounts(s, s.rawTracksRef, curTracks);
            } else {
                s.rawTracksRef = curTracks;
                _clearTrackDerived(s);
                _clearPlaylistDerived(s);
                s.history = null;
                root.catalogVersion++;
                root.playlistsVersion++;
                root.historyVersion++;
                root.playCountVersion++;
            }
        }

        const curPlaylists = MusicSources.playlists;
        if (curPlaylists !== s.rawPlaylistsRef) {
            s.rawPlaylistsRef = curPlaylists;
            _clearPlaylistDerived(s);
            root.playlistsVersion++;
        }

        const curHistory = MusicSources.history;
        if (curHistory !== s.rawHistoryRef) {
            s.rawHistoryRef = curHistory;
            s.history = null;
            root.historyVersion++;
        }
    }

    function invalidate(): void {
        const s = root._state;
        s.source = _sourceId();
        _clearAll(s);
        root.activeSource = s.source;
        root.catalogVersion++;
        root.playlistsVersion++;
        root.historyVersion++;
        root.playCountVersion++;
    }

    function stats(): var {
        const s = root._state;
        return {
            source: s.source,
            hasTracks: s.tracks !== null,
            hasAlbums: s.albums !== null,
            hasArtists: s.artists !== null,
            hasPlaylists: s.playlists !== null,
            hasTrackIndex: s.trackSearchIndex !== null,
            hasAlbumIndex: s.albumSearchIndex !== null,
            hasArtistIndex: s.artistSearchIndex !== null,
            hasPlaylistIndex: s.playlistSearchIndex !== null,
            normalizeBuilds: s.normalizeBuilds,
            albumBuilds: s.albumBuilds,
            artistBuilds: s.artistBuilds,
            playlistBuilds: s.playlistBuilds,
            trackIndexBuilds: s.trackIndexBuilds,
            playCountPatches: s.playCountPatches
        };
    }

    function _ensureTracks(): var {
        sync();
        const s = root._state;
        if (!s.source) return [];
        if (s.tracks === null) {
            const norm = SH.normalizeTracks(s.rawTracksRef || [], s.source);
            const map = Object.create(null);
            for (let i = 0; i < norm.length; i++) {
                const t = norm[i];
                if (t && t.videoId) map[t.videoId] = t;
            }
            s.tracks = norm;
            s.tracksById = map;
            s.normalizeBuilds++;
            if (s.trackSearchIndex !== null && !s.trackIndexIsNormalized) {
                const idx = s.trackSearchIndex;
                if (idx.length === norm.length) {
                    for (let i = 0; i < norm.length; i++)
                        idx[i].item = norm[i];
                } else {
                    for (let i = 0; i < idx.length; i++) {
                        const entry = idx[i];
                        if (entry && entry.id && map[entry.id])
                            entry.item = map[entry.id];
                    }
                }
                s.trackIndexIsNormalized = true;
            }
        }
        return s.tracks;
    }

    function tracks(): var {
        void root.catalogVersion;
        return _ensureTracks();
    }

    function tracksById(): var {
        void root.catalogVersion;
        _ensureTracks();
        return root._state.tracksById || ({});
    }

    function _ensureAlbums(): var {
        const list = _ensureTracks();
        const s = root._state;
        if (!s.source) return [];
        if (s.albums === null) {
            const grouped = SH.albumsFromTracks(list, s.source);
            const byId = Object.create(null);
            const byTitle = Object.create(null);
            for (let i = 0; i < grouped.length; i++) {
                const a = grouped[i];
                if (a.id && !byId[a.id]) byId[a.id] = a;
                if (a.title && !byTitle[a.title]) byTitle[a.title] = a;
            }
            s.albums = grouped;
            s.albumsById = byId;
            s.albumsByTitle = byTitle;
            s.albumBuilds++;
        }
        return s.albums;
    }

    function albums(): var {
        void root.catalogVersion;
        return _ensureAlbums();
    }

    function albumById(id: string, fallbackTitle): var {
        void root.catalogVersion;
        _ensureAlbums();
        const s = root._state;
        if (!s.source) return null;
        if (id && s.albumsById && s.albumsById[id]) return s.albumsById[id];
        const t = String(fallbackTitle || "").trim();
        if (t && s.albumsByTitle && s.albumsByTitle[t]) return s.albumsByTitle[t];
        return null;
    }

    function _ensureArtists(): var {
        const list = _ensureTracks();
        const s = root._state;
        if (!s.source) return [];
        if (s.artists === null) {
            const grouped = SH.artistsFromTracks(list, s.source);
            const byId = Object.create(null);
            const byName = Object.create(null);
            for (let i = 0; i < list.length; i++) {
                const t = list[i];
                const ids = t.artistIds;
                if (Array.isArray(ids)) {
                    for (let j = 0; j < ids.length; j++) {
                        const aid = ids[j];
                        if (!aid) continue;
                        if (!byId[aid]) byId[aid] = [];
                        byId[aid].push(t);
                    }
                }
                const nm = String(t.artist || "").trim().toLowerCase();
                if (nm) {
                    if (!byName[nm]) byName[nm] = [];
                    byName[nm].push(t);
                }
            }
            s.artists = grouped;
            s.artistTracksById = byId;
            s.artistTracksByName = byName;
            s.artistBuilds++;
        }
        return s.artists;
    }

    function artists(): var {
        void root.catalogVersion;
        return _ensureArtists();
    }

    function artistTracks(artistId: string, fallbackTitle): var {
        void root.catalogVersion;
        _ensureArtists();
        const s = root._state;
        if (!s.source) return [];
        if (artistId && s.artistTracksById && s.artistTracksById[artistId])
            return s.artistTracksById[artistId];
        const nm = String(fallbackTitle || "").trim().toLowerCase();
        if (nm && s.artistTracksByName && s.artistTracksByName[nm])
            return s.artistTracksByName[nm];
        return [];
    }

    function _ensurePlaylists(): var {
        sync();
        const s = root._state;
        if (!s.source) return [];
        if (s.playlists === null) {
            _ensureTracks();
            const list = SH.playlistsFromSource(s.rawPlaylistsRef || [], s.tracksById);
            const byId = Object.create(null);
            for (let i = 0; i < list.length; i++) {
                const p = list[i];
                if (p.id && !byId[p.id]) byId[p.id] = p;
                if (p.playlistId && !byId[p.playlistId]) byId[p.playlistId] = p;
            }
            s.playlists = list;
            s.playlistsById = byId;
            s.playlistBuilds++;
        }
        return s.playlists;
    }

    function playlists(): var {
        void root.catalogVersion;
        void root.playlistsVersion;
        return _ensurePlaylists();
    }

    function playlistById(id: string): var {
        void root.catalogVersion;
        void root.playlistsVersion;
        _ensurePlaylists();
        const s = root._state;
        if (!s.source || !id || !s.playlistsById) return null;
        return s.playlistsById[id] || null;
    }

    function genres(): var {
        void root.catalogVersion;
        const list = _ensureTracks();
        const s = root._state;
        if (!s.source) return [];
        if (s.genres === null)
            s.genres = SH.genresFromTracks(list);
        return s.genres;
    }

    function decades(): var {
        void root.catalogVersion;
        const list = _ensureTracks();
        const s = root._state;
        if (!s.source) return [];
        if (s.decades === null)
            s.decades = SH.decadesFromTracks(list);
        return s.decades;
    }

    function history(): var {
        void root.catalogVersion;
        void root.historyVersion;
        sync();
        const s = root._state;
        if (!s.source) return [];
        if (s.history === null) {
            const raw = s.rawHistoryRef || [];
            s.history = raw.length > 0 ? SH.normalizeTracks(raw, s.source) : [];
        }
        return s.history;
    }

    function rootFolders(configuredFolders): var {
        void root.catalogVersion;
        const list = _ensureTracks();
        const s = root._state;
        if (!s.source) return [];
        const cfg = Array.isArray(configuredFolders) ? configuredFolders : [];
        const key = cfg.map(f => typeof f === "string" ? f : String(f?.path || "")).join("\u0000");
        if (s.rootFolders === null || s.rootFoldersKey !== key) {
            s.rootFoldersKey = key;
            s.rootFolders = SH.rootFolderPaths(cfg, list);
        }
        return s.rootFolders;
    }

    function mostPlayed(limit): var {
        void root.catalogVersion;
        void root.playCountVersion;
        const list = _ensureTracks();
        const s = root._state;
        if (!s.source) return [];
        const max = Number(limit || 0) > 0 ? Number(limit) : 20;
        if (s.mostPlayed === null || s.mostPlayedLimit < max) {
            const played = [];
            for (let i = 0; i < list.length; i++) {
                const t = list[i];
                if (Number(t.playCount || 0) > 0) played.push(t);
            }
            played.sort((a, b) => (Number(b.playCount || 0) - Number(a.playCount || 0)));
            s.mostPlayed = played.slice(0, Math.max(max, 20));
            s.mostPlayedLimit = Math.max(max, 20);
        }
        return s.mostPlayed.length > max ? s.mostPlayed.slice(0, max) : s.mostPlayed;
    }

    function _ensureTrackSearchIndex(): var {
        sync();
        const s = root._state;
        if (!s.source) return [];
        if (s.trackSearchIndex === null) {
            const sourceList = s.tracks !== null ? s.tracks : (s.rawTracksRef || []);
            s.trackSearchIndex = SH.buildSearchIndex(sourceList, "tracks");
            s.trackIndexIsNormalized = (s.tracks !== null);
            s.trackIndexBuilds++;
        }
        return s.trackSearchIndex;
    }

    function _ensureAlbumSearchIndex(): var {
        const list = _ensureAlbums();
        const s = root._state;
        if (!s.source) return [];
        if (s.albumSearchIndex === null)
            s.albumSearchIndex = SH.buildSearchIndex(list, "albums");
        return s.albumSearchIndex;
    }

    function _ensureArtistSearchIndex(): var {
        const list = _ensureArtists();
        const s = root._state;
        if (!s.source) return [];
        if (s.artistSearchIndex === null)
            s.artistSearchIndex = SH.buildSearchIndex(list, "artists");
        return s.artistSearchIndex;
    }

    function _ensurePlaylistSearchIndex(): var {
        const list = _ensurePlaylists();
        const s = root._state;
        if (!s.source) return [];
        if (s.playlistSearchIndex === null)
            s.playlistSearchIndex = SH.buildSearchIndex(list, "playlists");
        return s.playlistSearchIndex;
    }

    function _materializeTrackResults(s, items): var {
        if (!items || items.length === 0 || s.trackIndexIsNormalized)
            return items || [];
        return SH.normalizeTracks(items, s.source);
    }

    // Public API for MusicSources.searchLocal(query, limit) and in-app pickers.
    function searchTracks(query: string, limit, excludeIds): var {
        void root.catalogVersion;
        const q = String(query || "").trim();
        if (!q || !_sourceId()) return [];
        const index = _ensureTrackSearchIndex();
        const items = SH.searchTrackIndex(index, q, Number(limit || 0), excludeIds || null);
        return _materializeTrackResults(root._state, items);
    }

    // Searches only the requested filter using its cached normalized index.
    function searchCatalog(query: string, filter: string, limit): var {
        void root.catalogVersion;
        if (filter === "playlists")
            void root.playlistsVersion;
        const q = String(query || "").trim();
        if (!q || !_sourceId()) return { items: [], best: null };
        const max = Number(limit || 0);
        let items = [];
        if (filter === "albums")
            items = SH.searchSimpleIndex(_ensureAlbumSearchIndex(), q, max);
        else if (filter === "artists")
            items = SH.searchSimpleIndex(_ensureArtistSearchIndex(), q, max);
        else if (filter === "playlists")
            items = SH.searchSimpleIndex(_ensurePlaylistSearchIndex(), q, max);
        else
            items = _materializeTrackResults(root._state, SH.searchTrackIndex(_ensureTrackSearchIndex(), q, max, null));
        return { items: items, best: items.length > 0 ? items[0] : null };
    }

    Connections {
        target: MusicSources
        function onCurrentChanged() { root.sync(); }
        function onTracksChanged() { root.sync(); }
        function onPlaylistsChanged() { root.sync(); }
        function onHistoryChanged() { root.sync(); }
    }

    Component.onCompleted: sync()
}
