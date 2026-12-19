pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 04 Rankings (§9.5): country segmented in the hero's action slot, banner of the first
// chart playlist on the right, then songs (when the service sends them), artists and
// chart playlists, in the order received.
MusicPage {
    id: root
    property string country: initialView.country || ""
    property string localCode: ""
    property string localName: ""
    viewExtras: ({ country: country })
    readonly property var chartData: query.data
    readonly property var sections: chartData?.sections || []
    function sectionOf(key) { return sections.find(s => s.title === key) || null; }
    readonly property var songs: sectionOf("songs")?.items || []
    readonly property var artists: sectionOf("artists")?.items || []
    readonly property var playlists: sections.filter(s => s.title !== "songs" && s.title !== "artists")
        .reduce((all, s) => all.concat(s.items || []), [])
    readonly property var featured: playlists[0] || null
    readonly property string regionName: country === "ZZ" ? Translation.tr("Global") : localName
    readonly property bool wide: width >= MusicStyle.trackAlbumMinWidth

    MusicQuery {
        id: query
        params: root.country ? { op: "charts", country: root.country } : { op: "charts" }
        extract: d => d?.sections || []
        onDataChanged: {
            if (!root.localName && root.country !== "ZZ" && data?.countries) {
                root.localName = data.countries.selected?.text || "";
                root.localCode = (data.countries.options || []).find(c => c !== "ZZ") || "";
            }
        }
    }
    model: root.songs
    delegate: MusicTrackRow {
        required property var modelData
        required property int index
        width: root.width
        item: modelData
        itemIndex: index
        count: root.songs.length
        numbered: true
        useIndexNumber: false
        leadText: modelData.rank || ""
        trend: modelData.trend === "neutral" ? "same" : modelData.trend || ""
        showAlbum: true
        current: !!modelData.videoId && modelData.videoId === MusicPlayer.current?.videoId
        onActivated: MusicStore.activate(modelData, root.songs, index, Translation.tr("Charts"))
    }

    header: Column {
        width: root.width
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.charts
            caption: Translation.tr("Explore · Charts")
            title: Translation.tr("Charts")
            meta: Translation.tr("In the order received from the service. The position only appears when the item has a ranking.")
            side: MusicBanner {
                visible: !!root.featured
                implicitHeight: MusicStyle.heroSpec.charts.min
                caption: Translation.tr("Playlist · %1").arg(root.regionName)
                title: root.featured?.title || ""
                body: Translation.tr("The full list in the service's order.")
                titleSize: MusicStyle.chartBannerTitle
                background: MusicStyle.colTertiaryContainer
                foreground: MusicStyle.colOnTertiaryContainer
                MusicButton {
                    kind: "ontc"
                    symbol: "play_arrow"
                    label: Translation.tr("Play")
                    onClicked: MusicStore.playContainer(root.featured, root.featured.title)
                }
            }
            MusicSegmented {
                items: [
                    { id: root.localCode, label: root.localName || Translation.tr("My country"), symbol: "flag" },
                    { id: "ZZ", label: Translation.tr("Global"), symbol: "public" }
                ]
                selectedId: root.country === "ZZ" ? "ZZ" : root.localCode
                onSelected: id => root.country = id
            }
        }
        MusicQueryState {
            width: parent.width
            query: query
            emptyTitle: Translation.tr("No charts for this region")
        }
        MusicSectionHead {
            width: parent.width
            visible: root.songs.length > 0 && query.ok
            title: Translation.tr("Top songs")
            subtitle: root.regionName
            MusicButton {
                kind: "tonal"
                symbol: "play_arrow"
                label: Translation.tr("Play all")
                onClicked: MusicPlayer.playCollection(root.songs, 0, Translation.tr("Charts"))
            }
        }
        MusicTrackHeader {
            width: parent.width
            visible: root.songs.length > 0 && query.ok
            numbered: true
            showAlbum: true
        }
    }

    footer: GridLayout {
        width: root.width
        visible: query.ok
        columns: root.wide ? 2 : 1
        columnSpacing: MusicStyle.gapHuge
        rowSpacing: MusicStyle.sectionTop
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 3
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: MusicStyle.sectionTop
            visible: root.artists.length > 0
            spacing: MusicStyle.rowGap
            MusicSectionHead {
                Layout.fillWidth: true
                Layout.bottomMargin: MusicStyle.sectionHeadGap - MusicStyle.rowGap
                title: Translation.tr("Top artists")
                subtitle: Translation.tr("Opens the artist page")
            }
            Repeater {
                model: root.artists
                MusicRankRow {
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    item: modelData
                    itemIndex: index
                    count: root.artists.length
                }
            }
        }
        ColumnLayout {
            id: lists
            Layout.fillWidth: true
            Layout.preferredWidth: 2
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: MusicStyle.sectionTop
            visible: root.playlists.length > 0
            spacing: MusicStyle.sectionHeadGap
            MusicSectionHead {
                Layout.fillWidth: true
                title: Translation.tr("Chart playlists")
            }
            MusicGrid {
                id: grid
                width: lists.width
                cell: MusicStyle.cardWidth
            }
            Flow {
                Layout.fillWidth: true
                spacing: MusicStyle.shelfGap
                Repeater {
                    model: root.playlists
                    MusicCard {
                        required property var modelData
                        required property int index
                        item: modelData
                        itemIndex: index
                        list: root.playlists
                        cardWidth: grid.cellWidth
                        subtitleOverride: root.regionName
                    }
                }
            }
        }
    }
}
