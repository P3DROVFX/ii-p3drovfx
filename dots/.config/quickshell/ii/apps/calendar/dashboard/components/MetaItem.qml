import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/** Icon 15 + text 12/500, gap 3: the metadata line under rows and cards. */
Row {
    id: root

    property string symbol: ""
    property string text: ""
    property color color: DashboardStyle.sub
    property real size: DashboardStyle.smallSize
    property int weight: DashboardStyle.weightMedium
    property real iconSize: 15
    property real maxTextWidth: 220

    spacing: 3

    MaterialSymbol {
        anchors.verticalCenter: parent.verticalCenter
        visible: root.symbol.length > 0
        text: root.symbol
        iconSize: root.iconSize
        color: root.color
    }

    DText {
        anchors.verticalCenter: parent.verticalCenter
        text: root.text
        size: root.size
        weight: root.weight
        color: root.color
        width: Math.min(implicitWidth, root.maxTextWidth)
    }
}
