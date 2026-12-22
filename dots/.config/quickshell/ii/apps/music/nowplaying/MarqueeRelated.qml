pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.modules.common.widgets
import qs.services
import qs.music
import "MarqueeLayout.js" as Layout

// Related music as a wall of tiles: songs, then the artists and albums behind them, set in
// rows that always reach both edges (short names take wider letters).
Item {
    id: root
    property string filter: "all"           // all | song | artist | album
    readonly property string videoId: MusicPlayer.current?.videoId || ""
    readonly property bool online: MusicSources.sourceKindOf(root.videoId) === "online"
    readonly property int columns: Math.max(1, Math.min(4, Math.round(width / 405)))

    readonly property alias view: list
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
                cover: cover, item: it, run: () => MusicPlayer.playCollection(root.songItems, root.songItems.findIndex(i => i.videoId === it.videoId), Translation.tr("Related")) });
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
    readonly property var songItems: root.items.filter(i => i.videoId && i.type !== "artist")

    readonly property int tileHeight: 120
    readonly property int gap: 4
    readonly property int nameSize: width < 700 ? 30 : 46
    readonly property int fixed: 12 + 96 + 18 + 22
    Repeater {
        id: probes
        model: root.steps
        Text {
            required property var modelData
            visible: false
            textFormat: Text.PlainText
            font.family: MusicStyle.fontMain
            font.pixelSize: 200
            font.letterSpacing: -4
            font.variableAxes: modelData
        }
    }
    readonly property var steps: [MusicStyle.axesMarquee[0], MusicStyle.axesMarquee[1], MusicStyle.axesMarquee[2], MusicStyle.axesMarquee[3]]
    MusicText {
        id: captionProbe
        visible: false
        font.pixelSize: MusicStyle.textLabelSize
        font.weight: MusicStyle.textLabelWeight
    }
    property var rows: []
    function layoutRows(): void {
        if (root.width <= 0 || probes.count < root.steps.length) return;
        const out = [];
        for (let i = 0; i < root.entries.length; i += root.columns) {
            const part = root.entries.slice(i, i + root.columns);
            // A lone last tile would stretch across the wall: leave it out of a full page.
            if (part.length < root.columns && out.length >= 3) break;
            const names = root.steps.map((_, s) => part.map(e => {
                probes.itemAt(s).text = e.title;
                return Math.min(root.width * 0.5, probes.itemAt(s).implicitWidth * root.nameSize / 200);
            }));
            const captions = part.map(e => { captionProbe.text = e.sub; return Math.min(240, captionProbe.implicitWidth); });
            const cells = Layout.justify(names, captions, root.fixed, root.width, root.gap);
            out.push(cells.map((c, j) => Object.assign({ entry: part[j] }, c)));
        }
        root.rows = out;
    }
    onEntriesChanged: Qt.callLater(root.layoutRows)
    onWidthChanged: Qt.callLater(root.layoutRows)
    onNameSizeChanged: Qt.callLater(root.layoutRows)

    ListView {
        id: list
        anchors.fill: parent
        clip: true
        spacing: root.gap
        model: root.rows
        boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        TouchpadScrollHandler {
            flickable: list
            forceEnabled: true
            bounce: MusicStyle.scrollBounce
        }
        delegate: Item {
            id: line
            required property var modelData
            required property int index
            width: list.width
            height: root.tileHeight
            Repeater {
                model: line.modelData
                AbstractButton {
                    id: tile
                    required property var modelData
                    required property int index
                    readonly property var entry: modelData.entry
                    readonly property bool first: line.index === 0
                    readonly property bool last: line.index === root.rows.length - 1
                    readonly property bool atEnd: index === line.modelData.length - 1
                    x: modelData.x
                    width: modelData.width
                    height: root.tileHeight
                    hoverEnabled: true
                    Accessible.role: Accessible.Button
                    Accessible.name: entry.title + ", " + entry.sub
                    onClicked: entry.run()
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        enabled: Boolean(tile.entry.item)
                        acceptedButtons: Qt.RightButton
                        onTapped: point => {
                            const p = tile.mapToItem(null, point.position.x, point.position.y);
                            MusicStore.openMenu("track", tile.entry.item, null, p.x, p.y);
                        }
                    }
                    background: Rectangle {
                        topLeftRadius: tile.first && tile.index === 0 ? 32 : 8
                        topRightRadius: tile.first && tile.atEnd ? 32 : 8
                        bottomLeftRadius: tile.last && tile.index === 0 ? 32 : 8
                        bottomRightRadius: tile.last && tile.atEnd ? 32 : 8
                        color: tile.down ? MusicStyle.marqueeWellActive : tile.hovered || tile.visualFocus ? MusicStyle.marqueeWellHover : MusicStyle.marqueeWell
                        Behavior on color {
                            enabled: MusicStyle.animate
                            ColorAnimation { duration: MusicStyle.motionFast.duration }
                        }
                        MusicFocusRing {
                            active: tile.visualFocus
                            inset: true
                            radiusValue: 8
                            ringColor: MusicStyle.marqueeInk
                        }
                    }
                    contentItem: Item {
                        MusicCover {
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            size: 96
                            radius: tile.entry.kind === "artist" ? 48 : 22
                            url: tile.entry.cover
                        }
                        Column {
                            x: 12 + 96 + 18
                            width: tile.width - x - 12
                            anchors.verticalCenter: parent.verticalCenter
                            MusicText {
                                width: parent.width
                                text: tile.entry.title
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                axes: root.steps[tile.modelData.step]
                                color: MusicStyle.marqueeInk
                                font.pixelSize: root.nameSize
                                font.letterSpacing: -root.nameSize * 0.02
                                lineHeightMode: Text.FixedHeight
                                lineHeight: Math.round(root.nameSize * 1.12)
                            }
                            MusicText {
                                width: parent.width
                                text: tile.entry.sub
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: MusicStyle.marqueeInk
                                font.pixelSize: MusicStyle.textLabelSize
                                font.weight: MusicStyle.textLabelWeight
                            }
                        }
                    }
                }
            }
        }
    }

    // Loading: the wall, empty and breathing.
    Column {
        anchors.fill: parent
        spacing: root.gap
        visible: root.loading
        clip: true
        SequentialAnimation on opacity {
            running: root.loading && MusicStyle.animate
            loops: Animation.Infinite
            NumberAnimation { from: 1; to: 0.5; duration: 700; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.5; to: 1; duration: 700; easing.type: Easing.InOutSine }
        }
        Repeater {
            model: 3
            Row {
                id: ghost
                required property int index
                spacing: root.gap
                Repeater {
                    model: root.columns
                    Rectangle {
                        required property int index
                        width: (root.width - root.gap * (root.columns - 1)) / root.columns
                        height: root.tileHeight
                        color: MusicStyle.marqueeWell
                        radius: 8
                    }
                }
            }
        }
    }
    Column {
        anchors.centerIn: parent
        spacing: MusicStyle.gapLarge
        visible: !root.loading && root.entries.length === 0
        MusicText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.failed ? Translation.tr("Could not load related songs") : Translation.tr("No related songs")
            color: MusicStyle.marqueeInk
            font.pixelSize: MusicStyle.textCardTitleSize
            font.weight: MusicStyle.textCardTitleWeight
        }
        NowPlayingStageButton {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.failed
            symbol: "refresh"
            text: Translation.tr("Try again")
            bg: MusicStyle.marqueeWell
            bgHover: MusicStyle.marqueeWellHover
            bgActive: MusicStyle.marqueeWellActive
            ink: MusicStyle.marqueeInk
            onClicked: root.online ? query.load(true) : root.loadSource()
        }
    }
}
