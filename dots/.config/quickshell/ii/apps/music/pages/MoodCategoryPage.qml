pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music
import "SourceHelpers.js" as SH

// 06 Categoria aberta (§9.7): back chip, hero with the category shape, playlists grid.
MusicPage {
    id: root
    readonly property int sourceDecadeValue: {
        const explicit = Number(args.sourceDecade || 0);
        if (isFinite(explicit) && explicit >= 1000 && explicit <= 2100)
            return Math.floor(explicit / 10) * 10;
        const m = String(args.id || "").match(/^decade:(\d{4})$/);
        return m ? Math.floor(Number(m[1]) / 10) * 10 : 0;
    }
    readonly property bool isSourceDecade: sourceDecadeValue > 0
    readonly property bool isSourceGenre: !isSourceDecade && (!MusicSources.online || !!args.sourceGenre)
    readonly property bool isSourceCollection: isSourceDecade || isSourceGenre
    readonly property string name: args.title || (isSourceDecade ? Translation.tr("%1s").arg(sourceDecadeValue) : "")

    function trackYear(t) {
        const raw = t?.year ?? t?.date ?? "";
        const n = Number(raw);
        if (isFinite(n) && n >= 1000 && n <= 2100) return Math.floor(n);
        if (!raw) return 0;
        const m = String(raw).match(/(?:^|\D)(\d{4})(?:\D|$)/);
        if (!m) return 0;
        const y = Number(m[1]);
        return (y >= 1000 && y <= 2100) ? y : 0;
    }

    readonly property var sourceTracks: {
        if (!isSourceCollection) return [];
        const all = SH.normalizeTracks(MusicSources.tracks, MusicSources.current);
        if (isSourceDecade) {
            return all
                .filter(t => {
                    const y = root.trackYear(t);
                    return y > 0 && Math.floor(y / 10) * 10 === root.sourceDecadeValue;
                })
                .sort((a, b) => (root.trackYear(b) - root.trackYear(a)) || String(a.title || "").localeCompare(String(b.title || "")));
        }
        const g = name.trim().toLowerCase();
        return all.filter(t => String(t.genre || "").trim().toLowerCase() === g);
    }
    MusicQuery {
        id: query
        params: !root.isSourceCollection ? ({ op: "mood", params: root.args.id }) : null
    }
    MusicGrid {
        id: grid
        width: root.width
    }
    listRows: root.isSourceCollection ? root.sourceTracks : (query.ok ? grid.rows(query.items) : [])
    spacing: root.isSourceCollection ? MusicStyle.listRowGap : 0
    delegate: Loader {
        id: itemLoader
        readonly property var modelData: root.rowData[index] ?? ({})
        required property int index
        width: root.width
        sourceComponent: root.isSourceCollection ? genreTrackRow : moodCardRow
        Component {
            id: genreTrackRow
            MusicTrackRow {
                item: itemLoader.modelData
                itemIndex: itemLoader.index
                count: root.sourceTracks.length
                numbered: true
                showCover: true
                showAlbum: true
                badge: itemLoader.modelData?.format ? String(itemLoader.modelData.format).toUpperCase() : ""
                onActivated: MusicPlayer.playCollection(root.sourceTracks, itemLoader.index, root.name)
            }
        }
        Component {
            id: moodCardRow
            MusicCardRow {
                items: itemLoader.modelData.items ?? []
                offset: itemLoader.modelData.offset ?? 0
                list: query.items
                cardWidth: grid.cellWidth
                sourceName: root.name
            }
        }
    }

    header: Column {
        width: root.width
        MusicButton {
            kind: "tonal"
            symbol: "arrow_back"
            label: root.isSourceCollection ? Translation.tr("Explore") : Translation.tr("Moods and genres")
            onClicked: {
                const target = root.isSourceCollection ? "explore" : "moods";
                if (MusicNav.canGoBack && MusicNav.backStack[MusicNav.backStack.length - 1]?.page === target)
                    MusicNav.back();
                else
                    MusicNav.go(target);
            }
        }
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.mood
            caption: root.isSourceDecade
                ? Translation.tr("Decade")
                : root.isSourceCollection
                ? Translation.tr("Genre")
                : Translation.tr("Mood")
            title: root.name
            meta: root.isSourceDecade
                ? Translation.tr("Songs from your local library tagged %1–%2.").arg(root.sourceDecadeValue).arg(root.sourceDecadeValue + 9)
                : root.isSourceCollection
                ? (MusicSources.local
                    ? Translation.tr("Songs from your local library with this genre tag.")
                    : Translation.tr("Songs from %1 with this genre.").arg(MusicSources.name))
                : Translation.tr("Playlists from the service for this moment.")
            side: Item {
                implicitHeight: MusicStyle.heroCategoryShape
                MusicShapeIcon {
                    anchors.right: parent.right
                    size: MusicStyle.heroCategoryShape
                    shape: "Cookie9Sided"
                    symbol: root.isSourceDecade ? "calendar_month" : MusicStore.moodIcon(root.name)
                    backgroundColor: MusicStyle.colSecondaryContainer
                    iconColor: MusicStyle.colOnSecondaryContainer
                }
            }
            MusicButton {
                visible: root.isSourceCollection ? root.sourceTracks.length > 0 : query.items.length > 0
                kind: "filled"
                symbol: "play_arrow"
                label: root.isSourceCollection ? Translation.tr("Play") : Translation.tr("Play a playlist")
                onClicked: root.isSourceCollection
                    ? MusicPlayer.playCollection(root.sourceTracks, 0, root.name)
                    : MusicStore.playContainer(query.items[0], root.name)
            }
        }
        MusicQueryState {
            width: parent.width
            visible: !root.isSourceCollection
            query: query
            skeleton: "cards"
            emptyTitle: Translation.tr("No playlists for this mood")
        }
        MusicEmptyState {
            width: parent.width
            visible: root.isSourceCollection && root.sourceTracks.length === 0
            kind: "empty"
            symbol: "music_note"
            title: root.isSourceDecade
                ? Translation.tr("No songs in this decade")
                : Translation.tr("No songs in this genre")
        }
    }
}
