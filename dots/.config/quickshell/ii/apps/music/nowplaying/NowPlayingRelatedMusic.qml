import QtQuick
import qs.services
import qs.music

// The songs, artists and albums related to the one playing, ordered for a wall of `columns`
// tiles. Data only: the marquee and relief Now Playing draw it.
Item {
    id: root
    property string filter: "all"           // all | song | artist | album
    property int columns: 2
    visible: false
    readonly property string videoId: MusicPlayer.current?.videoId || ""
    readonly property bool online: MusicSources.sourceKindOf(root.videoId) === "online"
    function reload(): void {
        if (root.online) query.load(true);
        else root.loadSource();
    }

    property int serial: 0
    property bool sourceLoading: false
    property string sourceError: ""
    property var sourceItems: []
    function loadSource(): void {
        const id = ++root.serial;
        root.sourceItems = [];
        root.sourceError = "";
        root.sourceLoading = !root.online && root.videoId.length > 0;
        if (!root.sourceLoading) return;
        MusicSources.request({ op: "sourceRelated", videoId: root.videoId }, res => {
            if (id !== root.serial) return;
            root.sourceLoading = false;
            if (res?.ok) root.sourceItems = Array.from(res.data?.tracks || []);
            else root.sourceError = Translation.tr("Could not load related songs");
        });
    }
    onVideoIdChanged: root.loadSource()
    Component.onCompleted: root.loadSource()
    MusicQuery {
        id: query
        params: root.online && root.videoId ? { op: "related", videoId: root.videoId, limit: MusicStyle.radioLimit } : null
    }
    readonly property var items: root.online ? (query.ok ? Array.from(query.items) : []) : root.sourceItems
    readonly property bool failed: root.online ? Boolean(query.error) : root.sourceError.length > 0
    readonly property bool loading: root.videoId.length > 0 && !root.failed && (root.online ? !query.ok : root.sourceLoading)

    // The service answers with songs: their artists and albums make the other tiles.
    readonly property var entries: {
        const songs = [], artists = [], albums = [], seen = ({});
        const once = key => key && !seen[key] ? (seen[key] = true) : false;
        const playing = MusicNav.artistsOf(MusicPlayer.current).map(a => a.name);
        for (const it of root.items) {
            const cover = it.thumbnail || it.coverUrl || "";
            if (it.type === "artist") {
                if (once("a:" + it.title)) artists.push({ kind: "artist", title: it.title, sub: Translation.tr("Artist"), cover: cover, run: () => MusicNav.openArtist(it.title, it.browseId) });
                continue;
            }
            if (!it.videoId) {
                if (once("c:" + it.title)) albums.push({ kind: "album", title: it.title,
                    sub: [it.type === "playlist" ? Translation.tr("Playlist") : Translation.tr("Album"), MusicStore.subtitle(it)].filter(Boolean).join(" · "),
                    cover: cover, run: () => MusicStore.activate(it, null, 0, it.title) });
                continue;
            }
            if (!once("s:" + it.videoId)) continue;
            const by = MusicNav.artistsOf(it);
            songs.push({ kind: "song", title: it.title, sub: Translation.tr("Song") + (by.length ? " · " + by.map(a => a.name).join(", ") : ""),
                cover: cover, item: it, run: () => MusicPlayer.playRadio(it, Translation.tr("Related")) });
            const lead = by[0];
            if (lead?.id && !playing.includes(lead.name) && once("a:" + lead.name))
                artists.push({ kind: "artist", title: lead.name, sub: Translation.tr("Artist"), cover: cover, run: () => MusicNav.openArtist(lead.name, lead.id) });
            const album = typeof it.album === "string" ? it.album : it.album?.name || it.albumName || "";
            const albumId = it.albumId || it.album?.id || "";
            if (album && albumId && album !== it.title && once("c:" + album))
                albums.push({ kind: "album", title: album, sub: [Translation.tr("Album"), lead?.name].filter(Boolean).join(" · "),
                    cover: cover, run: () => MusicNav.openAlbum(album, albumId) });
        }
        if (root.filter === "song") return songs;
        if (root.filter === "artist") return artists;
        if (root.filter === "album") return albums;
        // Everything: a row of songs, one of artists, one of albums, and again.
        const out = [], n = root.columns, pools = [songs, artists, albums];
        while (pools.some(p => p.length)) {
            for (const pool of pools) {
                const row = pool.splice(0, n);
                // A short row of artists or albums is filled up with songs.
                if (pool !== songs) while (row.length && row.length < n && songs.length) row.push(songs.shift());
                out.push(...row);
            }
        }
        return out;
    }
}
