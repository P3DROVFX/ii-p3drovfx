import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/**
 * A badge: a shape with a Material Symbol centred in it. Circles are a plain
 * Rectangle (a MaterialShape costs a canvas); `morphable` keeps a MaterialShape
 * even for the circle so a state change morphs instead of swapping items.
 */
Item {
    id: root

    property var shape: MaterialShape.Shape.Circle
    property real size: DashboardStyle.headerShape
    property color color: DashboardStyle.sc
    property string symbol: ""
    property real iconSize: Math.round(root.size / 2)
    property color iconColor: DashboardStyle.onsc
    property real fill: 1
    property bool morphable: false

    readonly property bool isCircle: root.shape === MaterialShape.Shape.Circle && !root.morphable

    implicitWidth: root.size
    implicitHeight: root.size

    Rectangle {
        anchors.fill: parent
        visible: root.isCircle
        radius: width / 2
        color: root.color
    }

    Loader {
        anchors.fill: parent
        active: !root.isCircle
        sourceComponent: MaterialShape {
            shape: root.shape
            color: root.color
            implicitSize: root.size
        }
    }

    MaterialSymbol {
        anchors.centerIn: parent
        visible: root.symbol.length > 0
        text: root.symbol
        iconSize: root.iconSize
        fill: root.fill
        color: root.iconColor
    }
}
