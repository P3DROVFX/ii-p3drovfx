import QtQuick
import Quickshell.Widgets
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// The phone's memory: how much is in use over a graph of the last minute.
DynCard {
    id: root
    property PerfReader reader
    radii: 23
    base: MonitorStyle.pc
    ClippingRectangle {
        anchors.fill: parent
        topLeftRadius: root.topLeftRadius
        topRightRadius: root.topRightRadius
        bottomRightRadius: root.bottomRightRadius
        bottomLeftRadius: root.bottomLeftRadius
        color: "transparent"
        contentUnderBorder: true
        Graph {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: Math.min(58, parent.height * 0.42)
            values: PhoneLink.perf.ram
            points: 30
            alignment: Graph.Alignment.Right
            color: MonitorStyle.onpc
            fillOpacity: 0.18
        }
    }
    MText { x: 16; y: 14; text: Translation.tr("MEMORY"); size: 12; axes: MonitorStyle.axesStrong; color: MonitorStyle.onpc }
    MaterialSymbol { visible: root.clickable; anchors { right: parent.right; top: parent.top; margins: 14 } text: "arrow_forward"; iconSize: 22; color: MonitorStyle.onpc }
    Row {
        x: 16
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
        spacing: 5
        MText { id: used; text: root.reader.sample?.ram ? ToolsFormat.gigabytes(root.reader.memoryUsed) : "—"; size: 58; leading: 52; axes: MonitorStyle.axesDigits; color: MonitorStyle.onpc }
        MText { anchors.baseline: used.baseline; text: `/ ${root.reader.memoryTotal} GB`; size: 16; tabular: false; axes: MonitorStyle.axesStrong; color: MonitorStyle.onpc }
    }
}
