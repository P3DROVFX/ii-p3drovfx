import QtQuick
import qs.iitools
import qs.monitor
import qs.monitor.components

/// Someone's picture cut to a shape, or their initial on it.
ShapedImage {
    id: root
    property var person
    property int turn: 0
    property real size: 72
    property bool round: false
    readonly property var _tone: ToolsShapes.tone(root.turn)
    width: root.size
    height: root.size
    source: root.person?.photo ?? ""
    shape: root.round ? MonitorStyle.shapes.circle : ToolsShapes.turn(root.turn)
    empty: root._tone[0]
    MText { anchors.centerIn: parent; visible: !root.ready; text: ToolsFormat.initial(root.person?.name ?? ""); size: root.size * 0.38; tabular: false; axes: MonitorStyle.axesValue; color: root._tone[1] }
}
