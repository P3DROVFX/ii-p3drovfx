pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// Local chart. rail = numbered tiles in columns; dock = podium (three tinted cards, giant
// numbers) and the rest numbered below. Immersive uses HomePosters.
Column {
    id: root
    property var block: ({})
    property string look: "rail"
    property bool narrow: false
    readonly property var items: block?.section?.items || []
    readonly property bool podium: look === "dock" && !narrow && items.length >= 3
    readonly property int first: podium ? 3 : 0
    readonly property int columns: Math.max(1, Math.min(3, Math.floor(width / (MusicStyle.tileMinWidth + MusicStyle.listLeadWidth))))
    readonly property int rows: Math.floor((items.length - first) / columns)
    spacing: MusicStyle.sectionHeadGap

    HomeHead {
        width: parent.width
        look: root.look
        title: root.block?.title || ""
        subtitle: Translation.tr("What people near you are playing")
        MusicButton {
            kind: "text"
            size: MusicStyle.buttonHeightSmall
            label: Translation.tr("See all")
            onClicked: MusicNav.openPlaylist(root.block?.title || "", root.block?.playlistId || "")
        }
        MusicButton {
            kind: "tonal"
            size: MusicStyle.buttonHeightSmall
            symbol: "play_arrow"
            fillIcon: true
            label: Translation.tr("Play all")
            onClicked: MusicPlayer.playCollection(root.items, 0, root.block?.title || "")
        }
    }

    Row {
        visible: root.podium
        width: parent.width
        spacing: MusicStyle.gap
        Repeater {
            model: root.podium ? root.items.slice(0, 3) : []
            Rectangle {
                id: place
                required property var modelData
                required property int index
                readonly property color ink: [MusicStyle.colOnPrimaryContainer, MusicStyle.colOnSecondaryContainer, MusicStyle.colOnTertiaryContainer][index]
                // First place is wider.
                width: (root.width - MusicStyle.gap * 2) * (index === 0 ? 0.4 : 0.3)
                height: MusicStyle.feedPodiumHeight
                radius: MusicStyle.bannerRadius + (placeHover.hovered ? MusicStyle.hoverRadiusStep : 0)
                Behavior on radius {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motion.duration }
                }
                color: [MusicStyle.colPrimaryContainer, MusicStyle.colSecondaryContainer, MusicStyle.colTertiaryContainer][index]
                HoverHandler { id: placeHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: MusicStore.activate(place.modelData, root.items, place.index, root.block?.title || "", true) }
                MusicTapTarget { label: (place.index + 1) + ". " + (place.modelData.title || ""); radiusValue: place.radius; onActivated: MusicStore.activate(place.modelData, root.items, place.index, root.block?.title || "", true) }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: point => {
                        const p = place.mapToItem(null, point.position.x, point.position.y);
                        MusicStore.openMenu("track", place.modelData, null, p.x, p.y);
                    }
                }
                MusicText {
                    x: MusicStyle.feedPad
                    y: MusicStyle.gapTiny
                    text: String(place.index + 1)
                    axes: MusicStyle.axesDisplay
                    color: place.ink
                    font.pixelSize: MusicStyle.feedPodiumNumber
                }
                MusicCover {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: MusicStyle.gapLarge
                    size: MusicStyle.feedPodiumCover
                    shape: MusicStyle.feedShapes[(place.index + (placeHover.hovered ? 3 : 0)) % MusicStyle.feedShapes.length]
                    url: place.modelData.thumbnail || ""
                }
                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: MusicStyle.gapLarge
                    anchors.leftMargin: MusicStyle.feedPad
                    MusicText {
                        width: parent.width
                        text: place.modelData.title || ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: place.ink
                        font.pixelSize: MusicStyle.dockCardTitleSize
                        font.weight: MusicStyle.textCardTitleWeight
                    }
                    MusicText {
                        width: parent.width
                        text: MusicStore.subtitle(place.modelData)
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: place.ink
                        opacity: 0.8
                        font.pixelSize: MusicStyle.textSmallSize
                    }
                }
            }
        }
    }

    // Reads down each column, like a printed chart.
    Grid {
        id: grid
        width: parent.width
        visible: root.rows > 0
        flow: Grid.TopToBottom
        columns: root.columns
        rows: Math.max(1, root.rows)
        columnSpacing: MusicStyle.gap
        rowSpacing: MusicStyle.tileGap
        Repeater {
            model: root.items.slice(root.first, root.first + root.rows * root.columns)
            Item {
                id: entry
                required property var modelData
                required property int index
                width: (grid.width - (root.columns - 1) * MusicStyle.gap) / root.columns
                height: MusicStyle.tileHeight
                MusicText {
                    width: MusicStyle.listLeadWidth
                    height: parent.height
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: String(root.first + entry.index + 1)
                    axes: MusicStyle.axesNumber
                    color: root.first + entry.index < 3 ? MusicStyle.colPrimary : MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.feedTitleSize
                }
                MusicTile {
                    x: MusicStyle.listLeadWidth
                    width: parent.width - x
                    item: entry.modelData
                    list: root.items
                    itemIndex: root.first + entry.index
                    sourceName: root.block?.title || ""
                    inOrder: true
                }
            }
        }
    }
}
