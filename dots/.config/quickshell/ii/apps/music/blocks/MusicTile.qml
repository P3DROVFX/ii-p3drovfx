pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// Compact horizontal tile for the dense home grid ("listen again"): cover, bold title,
// subtitle on its own surface. Hover tints the surface, rounds the cover a step further
// (shape is state) and shows a play button over it.
AbstractButton {
    id: root
    property var item: ({})
    property var list: []
    property int itemIndex: 0
    property string sourceName: ""
    readonly property bool current: !!item?.videoId && item.videoId === MusicPlayer.current?.videoId
    readonly property bool isArtist: item?.type === "artist"
    // HoverHandler, not `hovered`: the play button over the cover would end the hover.
    readonly property bool engaged: tileHover.hovered || root.visualFocus

    implicitHeight: MusicStyle.tileHeight
    leftPadding: (MusicStyle.tileHeight - MusicStyle.tileCover) / 2
    rightPadding: MusicStyle.gapLarge
    hoverEnabled: true
    Accessible.name: item?.title || ""
    onClicked: root.current ? MusicPlayer.togglePlay() : MusicStore.activate(item, list, itemIndex, sourceName)

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: point => {
            const p = root.mapToItem(null, point.position.x, point.position.y);
            MusicStore.openMenu(root.item?.videoId ? "track" : "collection", root.item, null, p.x, p.y);
        }
    }
    HoverHandler {
        id: tileHover
        cursorShape: Qt.PointingHandCursor
    }

    background: Rectangle {
        radius: MusicStyle.listRowRadius
        color: root.current ? MusicStyle.colSecondaryContainer
            : root.down ? MusicStyle.colLayer2Active
            : root.engaged ? MusicStyle.colLayer2Hover : MusicStyle.colLayer2
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
        MusicFocusRing {
            active: root.visualFocus
            radiusValue: parent.radius
        }
    }

    contentItem: RowLayout {
        spacing: MusicStyle.gap
        MusicCover {
            id: cover
            size: MusicStyle.tileCover
            url: root.item?.thumbnail || ""
            fallbackSymbol: root.isArtist ? "person" : "music_note"
            radius: root.isArtist ? (root.engaged ? MusicStyle.radiusNormal : MusicStyle.tileCover / 2)
                : (root.engaged ? MusicStyle.tileCover / 2 : MusicStyle.radiusSmall)
            scale: root.down ? 0.96 : (root.engaged ? 1.04 : 1)
            Behavior on radius {
                enabled: MusicStyle.animate
                NumberAnimation {
                    duration: MusicStyle.motionFast.duration
                    easing.type: MusicStyle.motionFast.type
                    easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                }
            }
            Behavior on scale {
                enabled: MusicStyle.animate
                NumberAnimation {
                    duration: MusicStyle.motionFast.duration
                    easing.type: MusicStyle.motionFast.type
                    easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                }
            }
            Loader {
                anchors.centerIn: parent
                active: root.engaged && !root.isArtist
                sourceComponent: MusicIconButton {
                    size: MusicStyle.iconButtonSmall
                    iconPx: MusicStyle.iconNormal
                    kind: "filled"
                    symbol: root.current && MusicPlayer.isPlaying ? "pause" : "play_arrow"
                    label: Translation.tr("Play")
                    onClicked: root.current ? MusicPlayer.togglePlay() : MusicStore.playContainer(root.item, root.sourceName)
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.listTitleGap
            MusicText {
                id: tileTitle
                Layout.fillWidth: true
                text: root.item?.title || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                axes: root.current ? MusicStyle.axesRowCurrent : MusicStyle.axesRowTitle
                color: root.current ? MusicStyle.colOnSecondaryContainer
                    : root.engaged ? MusicStyle.colPrimary : MusicStyle.colOnSurface
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
                font.pixelSize: MusicStyle.listTitleSize

                MusicLinkUnderline {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    active: root.engaged
                    activeOpacity: 0.85
                    lineWidth: Math.min(tileTitle.paintedWidth, tileTitle.width)
                    thickness: 1
                    color: tileTitle.color
                }
            }
            MusicText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: MusicStore.cardSubtitle(root.item)
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: root.current ? MusicStyle.colOnSecondaryContainer : MusicStyle.colSubtext
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
                font.pixelSize: MusicStyle.textSmallSize
                font.weight: MusicStyle.listSubtitleWeight
            }
        }
    }
}
