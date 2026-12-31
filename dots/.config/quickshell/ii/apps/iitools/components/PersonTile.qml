import QtQuick
import qs.iitools
import qs.monitor
import qs.monitor.components

/// Someone's face, or initial, in a Material shape over their first name.
DynCard {
    id: root
    property var person
    property int turn: 0
    property real side: 72
    height: root.side + 36
    radii: 23
    clickable: true
    base: "transparent"
    color: root.hovered ? MonitorStyle.alpha(MonitorStyle.tx, 0.07) : "transparent"
    label: root.person.name
    onClicked: ToolsStore.openContact(root.person.id)
    Face {
        id: face
        anchors.horizontalCenter: parent.horizontalCenter
        y: 8
        size: root.side
        person: root.person
        turn: root.turn
    }
    MText { anchors { top: face.bottom; topMargin: 7 } width: parent.width; horizontalAlignment: Text.AlignHCenter; text: root.person.name.split(" ")[0]; size: 13.5; leading: 18; tabular: false; axes: MonitorStyle.axesStrong }
}
