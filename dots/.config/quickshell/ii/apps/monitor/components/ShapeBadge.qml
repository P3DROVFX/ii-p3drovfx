import QtQuick
import QtQuick.Shapes
import qs.modules.common.widgets
import qs.monitor

/// A symbol in a cookie, flower or circle. `shape` is a path of MonitorStyle.shapes or MonitorNames.
Item {
    id: root
    property string shape: MonitorStyle.shapes.circle
    property string icon: ""
    property real size: 38
    property real iconSize: Math.round(root.size * 0.52)
    property color color: MonitorStyle.sc
    property color iconColor: MonitorStyle.onsc
    property bool filled: true

    implicitWidth: root.size
    implicitHeight: root.size

    // The path is centred on 0,0 with a radius of 50.
    Shape {
        x: root.size / 2
        y: root.size / 2
        scale: root.size / 100
        transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillColor: root.color
            PathSvg { path: root.shape }
        }
    }
    MaterialSymbol {
        anchors.centerIn: parent
        text: root.icon
        iconSize: root.iconSize
        color: root.iconColor
        fill: root.filled ? 1 : 0
    }
}
