import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.music

// Chart entry for artists (Rankings): rank, round photo, name, trend. Same surface as MusicTrackRow.
AbstractButton {
    id: root
    property var item: ({})
    property int itemIndex: 0
    property int count: 1
    readonly property string trend: item?.trend === "neutral" ? "" : item?.trend || ""
    implicitHeight: MusicStyle.listRowHeight
    leftPadding: 0
    rightPadding: MusicStyle.listRowPadRight
    hoverEnabled: true
    Accessible.name: item?.title || ""
    onClicked: {
        if (item?.type === "artist" || (!item?.videoId && !item?.playlistId))
            MusicNav.openArtist(item?.title || "", item?.browseId || "");
        else
            MusicStore.activate(item, null, 0, "");
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Rectangle {
        radius: MusicStyle.listRowRadius
        color: root.down ? MusicStyle.colLayer2Active : root.hovered ? MusicStyle.colLayer2Hover : MusicStyle.colLayer2
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
    }
    contentItem: RowLayout {
        spacing: MusicStyle.gap
        MusicText {
            Layout.preferredWidth: MusicStyle.listLeadWidth
            horizontalAlignment: Text.AlignHCenter
            text: root.item?.rank || ""
            axes: MusicStyle.axesNumber
            color: MusicStyle.colPrimary
            font.pixelSize: MusicStyle.listNumberSize
            font.features: MusicStyle.tabular
        }
        MusicCover {
            size: MusicStyle.listRowCover
            radius: MusicStyle.pill(MusicStyle.listRowCover)
            url: root.item?.thumbnail || ""
            fallbackSymbol: "person"
        }
        MusicText {
            readonly property bool linkActive: root.hovered || root.visualFocus || root.down
            Layout.fillWidth: true
            text: root.item?.title || ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            axes: MusicStyle.axesRowTitle
            color: linkActive ? MusicStyle.colPrimary : MusicStyle.colOnSurface
            opacity: root.down ? 0.78 : 1.0
            font.pixelSize: MusicStyle.listTitleSize

            Behavior on color {
                enabled: MusicStyle.animate
                ColorAnimation {
                    duration: MusicStyle.motionFast.duration
                    easing.type: MusicStyle.motionFast.type
                    easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                }
            }
            Behavior on opacity {
                enabled: MusicStyle.animate
                NumberAnimation {
                    duration: MusicStyle.motionFast.duration
                    easing.type: MusicStyle.motionFast.type
                    easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                }
            }

            MusicLinkUnderline {
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                active: parent.linkActive
                color: MusicStyle.colPrimary
                activeOpacity: root.down ? 0.78 : 1.0
            }
        }
        MusicIcon {
            visible: root.trend.length > 0
            Layout.preferredWidth: MusicStyle.chartTrendWidth
            symbol: root.trend === "up" ? "arrow_upward" : root.trend === "down" ? "arrow_downward" : "fiber_new"
            size: MusicStyle.iconSmall
            color: root.trend === "up" ? MusicStyle.colPrimary : root.trend === "down" ? MusicStyle.colError : MusicStyle.colTertiary
        }
    }
}
