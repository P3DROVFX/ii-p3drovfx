pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// Quick pick (§7.3): 64 high, cover 48 r12, "artist · album", ⋯. Playing = sc + graphic_eq.
AbstractButton {
    id: root
    property var item: ({})
    property var list: []
    property int itemIndex: 0
    property string sourceName: ""
    readonly property bool current: !!item?.videoId && item.videoId === MusicPlayer.current?.videoId
    readonly property var artistLinks: MusicNav.artistsOf(item)
    readonly property var albumInfo: MusicNav.albumOf(item)

    implicitHeight: MusicStyle.quickRowHeight
    leftPadding: MusicStyle.quickRowPadLeft
    rightPadding: MusicStyle.quickRowPadRight
    hoverEnabled: true
    Accessible.name: item?.title || ""
    onClicked: current ? MusicPlayer.togglePlay() : MusicStore.activate(item, list, itemIndex, sourceName)

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: point => {
            const p = root.mapToItem(null, point.position.x, point.position.y);
            MusicStore.openMenu("track", root.item, null, p.x, p.y);
        }
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    background: Rectangle {
        radius: MusicStyle.quickRowRadius
        color: root.current ? MusicStyle.colSecondaryContainer
            : root.down ? MusicStyle.colLayer2Active
            : root.hovered || root.visualFocus ? MusicStyle.colLayer2Hover : MusicStyle.colLayer2Transparent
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
            size: MusicStyle.quickRowCover
            radius: MusicStyle.quickRowCoverRadius
            url: root.item?.thumbnail || ""
            scale: root.down ? 0.96 : (root.hovered || root.visualFocus ? 1.04 : 1)
            Behavior on scale {
                enabled: MusicStyle.animate
                NumberAnimation {
                    duration: MusicStyle.motionFast.duration
                    easing.type: MusicStyle.motionFast.type
                    easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            MusicText {
                Layout.fillWidth: true
                text: root.item?.title || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: root.current ? MusicStyle.colOnSecondaryContainer
                    : root.hovered || root.visualFocus ? MusicStyle.colPrimary : MusicStyle.colOnSurface
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: MusicStyle.textLabelWeight
            }
            MusicArtistLinks {
                Layout.fillWidth: true
                visible: hasLinks
                artists: root.artistLinks
                albumName: root.albumInfo.name
                albumId: root.albumInfo.id
                color: MusicStyle.colSubtext
                hoverColor: MusicStyle.colPrimary
                pixelSize: MusicStyle.textSmallSize
                weight: MusicStyle.textSmallWeight
            }
        }
        MusicIcon {
            visible: root.current
            symbol: "graphic_eq"
            size: MusicStyle.iconNormal
            color: MusicStyle.colPrimary
        }
        MusicIconButton {
            id: more
            symbol: "more_vert"
            label: Translation.tr("More options")
            size: MusicStyle.iconButtonSmall
            iconPx: MusicStyle.iconNormal
            onClicked: MusicStore.openMenu("track", root.item, more, 0, 0)
        }
    }
}
