import QtQuick
import qs.monitor
import qs.monitor.components

/// An app icon over its name.
DynCard {
    id: root
    property real side: 50
    property string name: ""
    property string source: ""
    property string tip: ""
    property bool showsIcon: true
    height: root.side + 28
    radii: 20
    clickable: true
    base: "transparent"
    color: root.hovered ? MonitorStyle.alpha(MonitorStyle.tx, 0.07) : "transparent"
    label: root.tip || root.name
    AppIcon {
        id: icon
        anchors.horizontalCenter: parent.horizontalCenter
        y: 4
        size: root.side
        source: root.showsIcon ? root.source : ""
    }
    MText {
        anchors { top: icon.bottom; topMargin: 5 }
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: root.name
        size: 13
        leading: 18
        tabular: false
        axes: MonitorStyle.axesStrong
    }
    Tip { text: root.tip; shown: root.hovered }
}
