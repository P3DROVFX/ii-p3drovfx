import QtQuick
import qs.modules.common.widgets
import qs.iitools
import qs.monitor

/// An Android app's icon in the cut the person chose, or a generic one while there is none.
ShapedImage {
    id: root
    property real size: 50
    property string glyph: "android"
    property bool cut: true // notification icons come already cut
    implicitWidth: root.size
    implicitHeight: root.size
    width: root.size
    height: root.size
    outline: root.cut || !root.ready ? ToolsShapes.appIcon : ""
    empty: root.ready ? "transparent" : MonitorStyle.sc
    MaterialSymbol {
        anchors.centerIn: parent
        visible: !root.ready
        text: root.glyph
        iconSize: root.size * 0.52
        fill: 1
        color: MonitorStyle.onsc
    }
}
