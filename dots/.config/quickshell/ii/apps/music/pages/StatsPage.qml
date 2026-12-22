pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// "Your listening": what MusicStats counted on this computer, for the source in use. The
// chips pick a list made from it; every list is plain tracks, so it plays and selects.
MusicPage {
    id: root
    property string period: initialView.period || "month"
    property string list: initialView.list || "top"
    viewExtras: ({ period: period, list: list })
    readonly property string periodKey: period === "month" ? MusicStats.thisMonth : period === "year" ? MusicStats.thisYear : "all"
    function accepts(id): bool { return MusicSources.sourceKindOf(id) === MusicSources.current; }

    readonly property var lists: [
        { id: "top", label: Translation.tr("Most played"), symbol: "leaderboard", text: Translation.tr("What you came back to the most.") },
        { id: "finds", label: Translation.tr("New finds"), symbol: "explore", text: Translation.tr("First heard in the last 30 days, and played again since.") },
        { id: "forgotten", label: Translation.tr("Forgotten"), symbol: "history_toggle_off", text: Translation.tr("You used to play these; not in the last two months.") },
        { id: "never", label: Translation.tr("Never played"), symbol: "fiber_new", text: Translation.tr("In this library, still waiting for a first listen.") }
    ].filter(l => l.id !== "never" || !MusicSources.online)
    readonly property var currentList: lists.find(l => l.id === list) || lists[0]
    readonly property var tracks: {
        switch (currentList.id) {
        case "finds": return MusicStats.newFinds(100, accepts);
        case "forgotten": return MusicStats.forgotten(100, accepts);
        case "never": return Array.from(MusicSources.tracks || []).filter(t => MusicStats.playsOf(t.videoId) === 0 && !(t.playCount > 0)).slice(0, 500);
        default: return MusicStats.topTracks(periodKey, 100, accepts);
        }
    }
    readonly property var artists: MusicStats.topArtists(periodKey, 4, accepts).map(a => ({
        title: a.title, subtitle: Translation.tr("%1 plays").arg(a.plays), thumbnail: a.thumbnail, browseId: a.browseId, item: a
    }))
    readonly property var totals: MusicStats.totals(periodKey, MusicSources.current)

    model: root.tracks
    delegate: MusicTrackRow {
        required property var modelData
        required property int index
        width: root.width
        item: modelData
        itemIndex: index
        count: root.tracks.length
        numbered: root.list === "top"
        showCover: true
        showAlbum: true
        metaText: modelData.playCount > 0 ? Translation.tr("%1 plays").arg(modelData.playCount) : ""
        onActivated: MusicPlayer.playCollection(root.tracks, index, root.currentList.label)
    }

    header: Column {
        width: root.width
        spacing: MusicStyle.gapLarge
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.history
            caption: MusicSources.name
            title: Translation.tr("Your listening")
            meta: MusicIntegrations.prefs?.private
                ? Translation.tr("Private mode is on: nothing is being counted.")
                : Translation.tr("Counted on this computer after half a song is heard. It is never sent anywhere.")
            MusicButton {
                visible: root.tracks.length > 0
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                label: Translation.tr("Play")
                onClicked: MusicPlayer.playCollection(root.tracks, 0, root.currentList.label)
            }
            MusicIconButton {
                visible: MusicStats.totals("all").plays > 0
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "delete_history"
                label: Translation.tr("Erase what was counted")
                onClicked: MusicStore.confirm({
                    icon: "delete_history", danger: true,
                    title: Translation.tr("Erase your listening data?"),
                    body: Translation.tr("Play counts and listened time of every source go away. Your account history stays as it is."),
                    action: Translation.tr("Erase"), actionIcon: "delete_history", run: () => MusicStats.reset()
                })
            }
        }
        MusicChipRow {
            width: parent.width
            items: [
                { id: "month", label: Translation.tr("This month") },
                { id: "year", label: Translation.tr("This year") },
                { id: "all", label: Translation.tr("All time") }
            ]
            selectedId: root.period
            onSelected: id => root.period = id
        }
        GridLayout {
            width: parent.width
            visible: root.totals.plays > 0
            columns: root.width < MusicStyle.dockNarrowWidth ? 2 : 4
            columnSpacing: MusicStyle.gap
            rowSpacing: MusicStyle.gap
            Repeater {
                model: [
                    { value: MusicStyle.longDuration(Math.round(root.totals.seconds)), label: Translation.tr("listened"), bg: MusicStyle.colPrimaryContainer, fg: MusicStyle.colOnPrimaryContainer },
                    { value: String(root.totals.plays), label: Translation.tr("plays"), bg: MusicStyle.colSecondaryContainer, fg: MusicStyle.colOnSecondaryContainer },
                    { value: String(root.totals.tracks), label: Translation.tr("songs"), bg: MusicStyle.colLayer1, fg: MusicStyle.colOnSurface },
                    { value: String(root.totals.artists), label: Translation.tr("artists"), bg: MusicStyle.colLayer1, fg: MusicStyle.colOnSurface }
                ]
                Rectangle {
                    id: total
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: totalCol.implicitHeight + MusicStyle.panePad * 2
                    radius: MusicStyle.paneRadius
                    color: modelData.bg
                    Column {
                        id: totalCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: MusicStyle.panePad
                        MusicText {
                            width: parent.width
                            text: total.modelData.value
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: MusicStyle.textLabelSize
                            axes: MusicStyle.axesDisplay
                            color: total.modelData.fg
                            font.pixelSize: MusicStyle.spotlightTitleSize
                        }
                        MusicText {
                            width: parent.width
                            text: total.modelData.label
                            elide: Text.ElideRight
                            color: total.modelData.fg
                            opacity: 0.8
                            font.pixelSize: MusicStyle.textSmallSize
                        }
                    }
                }
            }
        }
        ImmersiveTopArtistsRow {
            width: parent.width
            visible: root.artists.length >= 2
            artists: root.artists
            title: Translation.tr("Artists you play most")
            subtitle: ""
            canSeeAll: false
            narrow: root.width < MusicStyle.narrowBreakpoint
        }
        MusicChipRow {
            width: parent.width
            items: root.lists
            selectedId: root.currentList.id
            onSelected: id => root.list = id
        }
        MusicText {
            width: parent.width
            text: root.currentList.text
            wrapMode: Text.Wrap
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textBodySize
            bottomPadding: MusicStyle.gapSmall
        }
        MusicEmptyState {
            width: parent.width
            visible: root.tracks.length === 0
            kind: "empty"
            symbol: root.currentList.symbol
            title: root.currentList.id === "top" ? Translation.tr("Nothing counted yet") : Translation.tr("Nothing here yet")
        }
    }
}
