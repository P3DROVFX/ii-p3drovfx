import QtQuick
import qs.monitor

/// A column at a page's side: it scrolls by itself, or (`flat`) is as tall as what it holds.
Rectangle {
    id: root
    property bool flat: false
    property real end: 20
    property alias spacing: body.spacing
    default property alias items: body.items
    readonly property alias flick: body
    implicitHeight: body.contentHeight + 20
    radius: MonitorStyle.radiusCard
    color: MonitorStyle.l1
    Scroller {
        id: body
        anchors { fill: parent; margins: 20; bottomMargin: 0 }
        interactive: !root.flat
        spacing: 14
        end: root.flat ? 20 : root.end
    }
}
