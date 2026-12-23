pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.modules.common.widgets
import qs.services
import qs.music

// Related music of the relief Now Playing: songs, artists and albums on a wall of glass cards.
Item {
    id: root
    required property ReliefMap map
    property point origin: Qt.point(0, 0)       // our corner on the page, for the glass
    readonly property int columns: width < 520 ? 1 : 2

    NowPlayingRelatedMusic {
        id: related
        columns: root.columns
    }

    MusicText {
        id: heading
        width: parent.width
        height: 48
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: Translation.tr("More like this")
        axes: MusicStyle.axesReliefTitle
        color: MusicStyle.reliefInk
        font.family: MusicStyle.fontTitle
        font.pixelSize: 26
        font.letterSpacing: -0.5
    }

    GridView {
        id: grid
        y: 54
        width: parent.width + 4                 // the last column keeps its gap outside
        height: parent.height - y
        cellWidth: Math.floor(width / root.columns)
        cellHeight: 142
        model: related.entries.length
        boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
        layer.enabled: true
        layer.effect: ReliefFade { view: grid }
        readonly property rect onPage: Qt.rect(root.origin.x, root.origin.y + y, width, height)
        readonly property int lastRow: Math.floor((count - 1) / root.columns)
        TouchpadScrollHandler {
            flickable: grid
            forceEnabled: true
            bounce: MusicStyle.scrollBounce
        }
        delegate: AbstractButton {
            id: card
            required property int index
            readonly property var entry: related.entries[index] ?? ({})
            readonly property int row: Math.floor(index / root.columns)
            readonly property bool atLeft: index % root.columns === 0
            readonly property bool atRight: index % root.columns === root.columns - 1
            readonly property bool below: index + root.columns < grid.count
            width: grid.cellWidth - 4
            height: 138
            padding: 0
            hoverEnabled: true
            Accessible.role: Accessible.Button
            Accessible.name: [entry.title, entry.sub].filter(Boolean).join(", ")
            onClicked: if (entry.run) entry.run()
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler {
                enabled: Boolean(card.entry.item)
                acceptedButtons: Qt.RightButton
                onTapped: point => {
                    const p = card.mapToItem(null, point.position.x, point.position.y);
                    MusicStore.openMenu("track", card.entry.item, null, p.x, p.y);
                }
            }
            background: Item {
                ReliefGlass {
                    id: glass
                    anchors.fill: parent
                    map: root.map
                    target: grid.onPage
                    topLeft: card.row === 0 && card.atLeft ? 32 : 8
                    topRight: card.row === 0 && card.atRight ? 32 : 8
                    bottomLeft: card.row === grid.lastRow && card.atLeft ? 32 : 8
                    bottomRight: !card.below && (card.atRight || card.index === grid.count - 1) ? 32 : 8
                }
                Rectangle {
                    anchors.fill: parent
                    topLeftRadius: glass.topLeft
                    topRightRadius: glass.topRight
                    bottomLeftRadius: glass.bottomLeft
                    bottomRightRadius: glass.bottomRight
                    color: card.down ? MusicStyle.reliefPress : card.hovered || card.visualFocus ? MusicStyle.reliefHover : "transparent"
                    MusicFocusRing {
                        active: card.visualFocus
                        inset: true
                        radiusValue: 8
                        ringColor: MusicStyle.reliefInk
                    }
                }
            }
            contentItem: Item {
                MusicCover {
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    size: 108
                    radius: card.entry.kind === "artist" ? 54 : 20
                    url: card.entry.cover || ""
                    fallbackBackground: MusicStyle.colTertiaryContainer
                    fallbackColor: MusicStyle.colOnTertiaryContainer
                }
                Column {
                    x: 136
                    width: card.width - x - 14
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    MusicText {
                        width: parent.width
                        text: card.entry.title || ""
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        axes: MusicStyle.axesReliefText
                        color: MusicStyle.reliefInk
                        font.family: MusicStyle.fontTitle
                        font.pixelSize: 25
                        font.letterSpacing: -0.5
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 28
                    }
                    MusicText {
                        width: parent.width
                        text: card.entry.sub || ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: MusicStyle.reliefInk
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 20
                    }
                }
            }
        }
    }

    // Loading: the wall, empty and breathing.
    Grid {
        y: 54
        columns: root.columns
        spacing: 4
        visible: related.loading
        SequentialAnimation on opacity {
            running: related.loading && MusicStyle.animate
            loops: Animation.Infinite
            NumberAnimation { from: 1; to: 0.5; duration: 700; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.5; to: 1; duration: 700; easing.type: Easing.InOutSine }
        }
        Repeater {
            model: root.columns * 2
            Rectangle {
                width: (root.width - 4 * (root.columns - 1)) / root.columns
                height: 138
                radius: 8
                color: MusicStyle.reliefGlass
            }
        }
    }
    Column {
        y: 66
        spacing: 16
        visible: !related.loading && related.entries.length === 0
        MusicText {
            text: related.failed ? Translation.tr("Could not load related songs") : Translation.tr("No related songs")
            color: MusicStyle.reliefInk
            font.pixelSize: 18
            font.weight: Font.DemiBold
        }
        ReliefButton {
            map: root.map
            visible: related.failed
            symbol: "refresh"
            text: Translation.tr("Try again")
            onClicked: related.reload()
        }
    }
}
