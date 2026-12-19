import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.music

// Chart entry for artists (Rankings): rank, round photo, name, trend. Group radii 23/6.
AbstractButton {
    id: root
    property var item: ({})
    property int itemIndex: 0
    property int count: 1
    readonly property string trend: item?.trend === "neutral" ? "" : item?.trend || ""
    implicitHeight: MusicStyle.trackRowHeight
    leftPadding: MusicStyle.trackRowPadLeft
    rightPadding: MusicStyle.trackRowPadRight
    hoverEnabled: true
    Accessible.name: item?.title || ""
    onClicked: MusicStore.activate(item, null, 0, "")
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Rectangle {
        topLeftRadius: root.itemIndex === 0 ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
        topRightRadius: topLeftRadius
        bottomLeftRadius: root.itemIndex === root.count - 1 ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
        bottomRightRadius: bottomLeftRadius
        color: root.hovered ? MusicStyle.colSurfaceHigh : MusicStyle.colLayer2
    }
    contentItem: RowLayout {
        spacing: MusicStyle.gap
        MusicText {
            Layout.preferredWidth: MusicStyle.trackLeadWidth
            horizontalAlignment: Text.AlignHCenter
            text: root.item?.rank || ""
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textBodySize
            font.weight: MusicStyle.textLabelWeight
        }
        MusicCover {
            size: MusicStyle.trackCover
            radius: MusicStyle.pill(MusicStyle.trackCover)
            url: root.item?.thumbnail || ""
            fallbackSymbol: "person"
        }
        MusicText {
            Layout.fillWidth: true
            text: root.item?.title || ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: MusicStyle.colOnSurface
            font.pixelSize: MusicStyle.textLabelSize
            font.weight: MusicStyle.textLabelWeight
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
