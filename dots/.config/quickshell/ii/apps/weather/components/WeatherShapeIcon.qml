import QtQuick
import qs.clock.components
import qs.modules.common.widgets

/** MaterialShape with a centered MaterialSymbol inside. */
Item {
    id: root

    property int shape: MaterialShape.Shape.Cookie12Sided
    property string symbol: "clear_day"
    property real boxSize: 52
    property real iconSize: Math.round(root.boxSize * 0.5)
    property int iconFill: 1
    property color colShape: WeatherStyle.colPrimaryContainer
    property color colIcon: WeatherStyle.colOnPrimaryContainer

    implicitWidth: Math.round(root.boxSize)
    implicitHeight: Math.round(root.boxSize)

    MaterialShape {
        anchors.fill: parent
        shape: root.shape
        color: root.colShape
    }

    MaterialSymbol {
        anchors.centerIn: parent
        text: root.symbol
        iconSize: Math.round(root.iconSize)
        fill: root.iconFill
        color: root.colIcon
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
    }
}
