pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.bubble

RestingSideSlot {
id: updateSlot
sideId: "update"
contentWidth: face.glanceSize

AuxiliaryBubbleContent {
    anchors.verticalCenter: parent.verticalCenter
    width: face.glanceSize
    activityId: face.isPresent("update") ? "update" : ""
    diameter: face.glanceSize
    glanceOnly: true
}

MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: ShellUpdates.launchUpdate()
}
}
