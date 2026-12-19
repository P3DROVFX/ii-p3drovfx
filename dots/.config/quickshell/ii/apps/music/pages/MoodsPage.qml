pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 06 Momentos e gêneros (§9.7): one group per service block. The first group uses mood
// tiles (4 columns); the others are genre tiles (6 columns). Names come from the service.
MusicPage {
    id: root
    readonly property bool narrow: width < MusicStyle.narrowBreakpoint
    MusicQuery {
        id: query
        params: ({ op: "moods" })
        extract: d => Array.isArray(d) ? d : d?.sections || []
    }
    model: query.ok ? query.items : []
    spacing: MusicStyle.sectionTop
    delegate: Column {
        id: group
        required property var modelData
        required property int index
        width: root.width
        spacing: MusicStyle.sectionHeadGap
        MusicSectionHead {
            width: parent.width
            title: group.modelData.title || ""
        }
        GridLayout {
            width: parent.width
            columns: group.index === 0 ? (root.narrow ? MusicStyle.gridColumnsMin : MusicStyle.moodColumnsPage)
                : (root.narrow ? MusicStyle.moodColumnsWide : MusicStyle.genreColumns)
            columnSpacing: MusicStyle.gap
            rowSpacing: MusicStyle.gap
            Repeater {
                model: group.modelData.items || []
                Loader {
                    id: tile
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    sourceComponent: group.index === 0 ? moodTile : genreTile
                    Component {
                        id: moodTile
                        MusicMoodTile {
                            label: tile.modelData.title || ""
                            symbol: MusicStore.moodIcon(tile.modelData.title || "")
                            colorIndex: tile.index
                            onClicked: MusicNav.go("mood", { id: tile.modelData.params, title: tile.modelData.title })
                        }
                    }
                    Component {
                        id: genreTile
                        MusicGenreTile {
                            label: tile.modelData.title || ""
                            onClicked: MusicNav.go("mood", { id: tile.modelData.params, title: tile.modelData.title })
                        }
                    }
                }
            }
        }
    }

    header: Column {
        width: root.width
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.moods
            caption: Translation.tr("Explore")
            title: Translation.tr("Moods and genres")
            meta: Translation.tr("Groups and names come from the service and change with the region.")
            side: Item {
                implicitHeight: MusicStyle.heroShape + MusicStyle.heroShapeSmall / 2
                MusicShapeIcon {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    size: MusicStyle.heroShape
                    shape: "Flower"
                    symbol: "mood"
                    backgroundColor: MusicStyle.colTertiaryContainer
                    iconColor: MusicStyle.colOnTertiaryContainer
                }
                MusicShapeIcon {
                    anchors.right: parent.right
                    anchors.rightMargin: MusicStyle.heroShape - MusicStyle.heroShapeSmall / 2
                    anchors.top: parent.top
                    size: MusicStyle.heroShapeSmall
                    shape: "Cookie9Sided"
                    symbol: "music_note"
                    backgroundColor: MusicStyle.colSecondaryContainer
                    iconColor: MusicStyle.colOnSecondaryContainer
                }
            }
        }
        MusicQueryState {
            width: parent.width
            query: query
            skeleton: "cards"
            emptyTitle: Translation.tr("No moods for this region")
        }
    }
    footer: Item {
        width: root.width
        height: MusicStyle.sectionTop
    }
}
